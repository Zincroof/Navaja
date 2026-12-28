import AppKit
import CoreLocation
import os.log

/// Screen warmth, light and dark mode, and wallpaper by time of day. One timer waits for
/// the next change; only while the warmth glides does it fire more often, every half
/// minute or so. Off, there is no timer at all.
@MainActor
final class DayNightService: NSObject, ObservableObject {
    static let shared = DayNightService()

    @Published var settings: DayNightSettings {
        didSet {
            guard settings != oldValue else { return }
            UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: Keys.settings)
            if !oldValue.switchesAppearance || !settings.switchesAppearance { applied.appearance = nil }
            if settings.switchesWallpaper != oldValue.switchesWallpaper
                || settings.dayWallpaper != oldValue.dayWallpaper
                || settings.nightWallpaper != oldValue.nightWallpaper { applied.wallpaper = nil }
            if oldValue.switchesWallpaper, !settings.switchesWallpaper { restoreWallpaper() }
            update()
        }
    }
    @Published private(set) var phase = DayNightSettings.Phase(isNight: true)
    @Published private(set) var isLocating = false
    @Published private(set) var locationError: String?

    private enum Keys {
        static let settings = "crisp.dayNight"
        static let applied = "crisp.dayNight.applied"
        static let wallpapers = "crisp.dayNight.originalWallpapers"
    }

    /// The last change acted on, so a mode or wallpaper the user picks in between stays
    /// until the next one, also across a relaunch.
    private struct Applied: Codable, Equatable {
        var appearance: String?
        var wallpaper: String?
    }

    private var applied: Applied {
        didSet {
            if applied != oldValue { UserDefaults.standard.set(try? JSONEncoder().encode(applied), forKey: Keys.applied) }
        }
    }

    private static let log = Logger(subsystem: "com.crisp.app", category: "daynight")
    private var timer: Timer?
    private var settleTask: Task<Void, Never>?
    private var preview: Double?
    private var location: CLLocationManager?

    private override init() {
        func load<T: Decodable>(_ key: String) -> T? {
            UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        settings = load(Keys.settings) ?? DayNightSettings()
        applied = load(Keys.applied) ?? Applied()
        super.init()
    }

    func start() {
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor () -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { action() } }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        // macOS drops the colour tables when screens wake or change.
        observe(workspace, NSWorkspace.didWakeNotification) { [weak self] in self?.updateAfterSettling() }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { [weak self] in self?.updateAfterSettling() }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.updateAfterSettling() }
        observe(.default, .NSSystemClockDidChange) { [weak self] in self?.update() }
        observe(.default, .NSSystemTimeZoneDidChange) { [weak self] in
            guard let self else { return }
            if self.settings.schedule == .sun, self.settings.place?.isDetected == true { self.detectLocation() }
            self.update()
        }
        update()
    }

    /// Shows a warmth while its slider is dragged, whatever the time; nil ends it.
    func preview(_ kelvin: Double?) {
        preview = kelvin
        update()
    }

    /// Re-applies Day/Night warmth (or neutral 6500 K if off). Called when Skylight releases warmth control.
    func reapplyWarmth() {
        let warmth = settings.warmth(at: Date())
        GammaService.shared.setWarmth(WarmthFactors(kelvin: preview ?? warmth.kelvin))
    }

    private func updateAfterSettling() {
        guard isActive else { return }
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.update()
            GammaService.shared.rewriteWarmth()
            self.applyWallpaper()  // a display that just joined
        }
    }

    private var isActive: Bool {
        settings.warmthOn || (settings.schedule != .manual && (settings.switchesAppearance || settings.switchesWallpaper))
    }

    private func update() {
        timer?.invalidate()
        timer = nil
        let now = Date()
        let current = settings.phase(at: now)
        if current != phase { phase = current }
        let warmth = settings.warmth(at: now)
        if preview != nil || !SkylightService.shared.isControllingWarmth {
            GammaService.shared.setWarmth(WarmthFactors(kelvin: preview ?? warmth.kelvin))
        }
        guard isActive, let since = current.since else { return }

        let day = Calendar.current.dateComponents([.year, .month, .day], from: since)
        let change = "\(current.isNight ? "night" : "day") \(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
        if settings.switchesAppearance, applied.appearance != change {
            applied.appearance = change
            let effects = CoreBrightnessService.shared
            let isDark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            if effects.darkModeAvailable, isDark != current.isNight { effects.setDarkMode(current.isNight) }
        }
        if settings.switchesWallpaper, applied.wallpaper != change {
            applied.wallpaper = change
            applyWallpaper()
        }
        guard let next = [warmth.next, current.next].compactMap({ $0 }).min() else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer.tolerance = min(30, next.timeIntervalSince(now) / 10)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: - Wallpaper

    private func applyWallpaper() {
        guard settings.switchesWallpaper, phase.since != nil,
              let path = phase.isNight ? settings.nightWallpaper : settings.dayWallpaper,
              FileManager.default.fileExists(atPath: path) else { return }
        let url = URL(fileURLWithPath: path)
        var originals = UserDefaults.standard.dictionary(forKey: Keys.wallpapers) as? [String: String] ?? [:]
        for screen in NSScreen.screens {
            guard let id = Self.uuid(screen) else { continue }
            let current = NSWorkspace.shared.desktopImageURL(for: screen)
            if originals[id] == nil, let current { originals[id] = current.path }
            guard current?.path != path else { continue }
            Self.set(url, on: screen)
        }
        UserDefaults.standard.set(originals, forKey: Keys.wallpapers)
    }

    private func restoreWallpaper() {
        let originals = UserDefaults.standard.dictionary(forKey: Keys.wallpapers) as? [String: String] ?? [:]
        for screen in NSScreen.screens {
            if let path = Self.uuid(screen).flatMap({ originals[$0] }), FileManager.default.fileExists(atPath: path) {
                Self.set(URL(fileURLWithPath: path), on: screen)
            }
        }
        UserDefaults.standard.removeObject(forKey: Keys.wallpapers)
    }

    private static func set(_ url: URL, on screen: NSScreen) {
        do {
            try NSWorkspace.shared.setDesktopImageURL(
                url, for: screen, options: NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:])
        } catch {
            log.error("wallpaper refused: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func uuid(_ screen: NSScreen) -> String? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
            .flatMap { DisplayInfo.cgDisplayUUID($0) }
    }

    // MARK: - Location

    /// Asks macOS once, at the user's click. Only the place, to a kilometre, is kept.
    func detectLocation() {
        let manager = location ?? CLLocationManager()
        location = manager
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        locationError = nil
        isLocating = true
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()  // carries on in the delegate
        } else {
            request(manager)
        }
    }

    private func request(_ manager: CLLocationManager) {
        guard isLocating else { return }
        switch manager.authorizationStatus {
        case .notDetermined: break
        case .denied, .restricted:
            endLocating(error: String(localized: "Location access is off. Turn it on in System Settings > Privacy & Security > Location Services, or enter a city."))
        default: manager.requestLocation()
        }
    }

    private func endLocating(error: String?) {
        isLocating = false
        locationError = error
        location?.delegate = nil
        location = nil
    }

    static func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }
}

extension DayNightService: @preconcurrency CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { request(manager) }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let found = locations.last?.coordinate {
            settings.place = GeoPlace(name: String(localized: "Current Location"), latitude: found.latitude,
                                      longitude: found.longitude, isDetected: true)
        }
        endLocating(error: nil)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        endLocating(error: String(localized: "Could not find your location. Enter a city instead."))
    }
}
