import AppKit
import Foundation

/// Opt-in Windowless-Room Skylight: gently shifts display brightness and color temperature
/// along a smooth solar arc across the day.
///
/// Dormant at launch when disabled (zero timers, zero display writes). When enabled, wakes
/// once every 5 minutes with a 60-second tolerance and reapplies after system wake or display changes.
@MainActor
final class SkylightService: ObservableObject {
    static let shared = SkylightService()

    @Published var config: SkylightConfig {
        didSet {
            guard config != oldValue else { return }
            save()
            if config.isEnabled != oldValue.isEnabled {
                if config.isEnabled {
                    start()
                } else {
                    stop(restoreWarmth: true)
                }
            } else if config.isEnabled {
                if oldValue.adjustWarmth && !config.adjustWarmth {
                    DayNightService.shared.reapplyWarmth()
                }
                if oldValue.adjustBrightness && !config.adjustBrightness {
                    restoreSavedBrightness()
                }
                applyNow()
            } else {
                refreshSample()
            }
        }
    }

    @Published private(set) var currentSample: SkylightSample
    /// Optional hour-of-day preview while dragging the scrubber in `SkylightView`.
    @Published var previewHour: Double? {
        didSet {
            guard previewHour != oldValue else { return }
            if previewHour != nil {
                applyNow()
            } else if config.isEnabled {
                applyNow()
            } else {
                refreshSample()
                DayNightService.shared.reapplyWarmth()
                restoreSavedBrightness()
            }
        }
    }

    /// True while Skylight owns screen warmth (either active or interactively previewing).
    var isControllingWarmth: Bool {
        (config.isEnabled || previewHour != nil) && config.adjustWarmth
    }

    private static let storageKey = "navaja.skylight.config"
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var settleTask: Task<Void, Never>?
    private var brightnessTask: Task<Void, Never>?
    private var savedBrightness: [String: Double] = [:]

    private init() {
        let loaded: SkylightConfig
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(SkylightConfig.self, from: data) {
            loaded = saved
        } else {
            loaded = SkylightConfig()
        }
        self.config = loaded
        self.currentSample = SkylightCore.sample(at: SkylightCore.hourOfDay(for: Date()), config: loaded)
        if loaded.isEnabled {
            start()
        }
    }

    func refreshSample() {
        let hour = previewHour ?? SkylightCore.hourOfDay(for: Date())
        currentSample = SkylightCore.sample(at: hour, config: config)
    }

    func stopOnQuit() {
        stop(restoreWarmth: false)
    }

    // MARK: - Lifecycle

    private func start() {
        installObservers()
        scheduleTimer()
        applyNow()
    }

    private func stop(restoreWarmth: Bool) {
        timer?.invalidate()
        timer = nil
        settleTask?.cancel()
        settleTask = nil
        brightnessTask?.cancel()
        brightnessTask = nil
        removeObservers()
        previewHour = nil
        refreshSample()
        if restoreWarmth {
            DayNightService.shared.reapplyWarmth()
            restoreSavedBrightness()
        } else {
            savedBrightness.removeAll()
        }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let next = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyNow()
            }
        }
        next.tolerance = 60
        timer = next
    }

    private func installObservers() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let wake = workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.applyAfterSettling() }
        }
        let screenWake = workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.applyAfterSettling() }
        }
        let screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.applyAfterSettling() }
        }
        let clock = NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.applyNow() }
        }
        let tz = NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.applyNow() }
        }
        observers = [wake, screenWake, screens, clock, tz]
    }

    private func removeObservers() {
        guard !observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        for obs in observers {
            workspace.removeObserver(obs)
            NotificationCenter.default.removeObserver(obs)
        }
        observers.removeAll()
    }

    private func applyAfterSettling() {
        guard config.isEnabled else { return }
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self, self.config.isEnabled else { return }
            self.applyNow()
            if self.config.adjustWarmth {
                GammaService.shared.rewriteWarmth()
            }
        }
    }

    func applyNow() {
        refreshSample()
        guard config.isEnabled || previewHour != nil else { return }
        let sample = currentSample

        if config.adjustWarmth {
            GammaService.shared.setWarmth(WarmthFactors(kelvin: sample.kelvin))
        }

        if config.adjustBrightness {
            let displays = DisplayManagerAccessor.shared.displays
            captureBrightnessSnapshotIfNeeded(displays: displays)
            let batteryCap: Double? = BatteryModeService.shared.isActive
                ? Double(BatteryModeService.shared.targetPercent)
                : nil
            brightnessTask?.cancel()
            brightnessTask = Task { @MainActor in
                for display in displays {
                    guard !Task.isCancelled else { return }
                    let target = SkylightCore.effectiveBrightness(
                        targetPercent: sample.brightnessPercent,
                        isBuiltin: display.isBuiltin,
                        batteryCapPercent: batteryCap
                    )
                    // Avoid redundant DDC/brightness writes when already within 1%.
                    if abs(display.brightness - target) >= 1.0 {
                        await BrightnessService.shared.setBrightness(target, for: display, isAutoAdjust: true)
                    }
                }
            }
        }
    }

    private func captureBrightnessSnapshotIfNeeded(displays: [DisplayInfo]) {
        for display in displays where savedBrightness[display.displayUUID] == nil {
            savedBrightness[display.displayUUID] = display.brightness
        }
    }

    private func restoreSavedBrightness() {
        guard !savedBrightness.isEmpty else { return }
        let snapshot = savedBrightness
        savedBrightness.removeAll()
        let displays = DisplayManagerAccessor.shared.displays
        brightnessTask?.cancel()
        brightnessTask = Task { @MainActor in
            for display in displays {
                guard !Task.isCancelled, let prior = snapshot[display.displayUUID] else { continue }
                if abs(display.brightness - prior) >= 1.0 {
                    await BrightnessService.shared.setBrightness(prior, for: display, isAutoAdjust: true)
                }
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
