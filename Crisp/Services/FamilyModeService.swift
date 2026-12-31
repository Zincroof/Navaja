import AppKit
import AudioToolbox
import CoreAudio
import Foundation
import UniformTypeIdentifiers

/// Family & Kid Mode (`family-dns`).
/// Strictly off by default: zero timers, zero CoreAudio listeners, zero brightness changes
/// when inactive. When active, enforces optional session timer (Auto-Lock / Auto-Logout),
/// volume ceiling, bedtime dim / grayscale wind-down, and parent PIN guard.
@MainActor
final class FamilyModeService: ObservableObject {
    static let shared = FamilyModeService()

    private enum Keys {
        static let pinHash = "navaja.family.pinHash"
        static let dnsPreset = "navaja.family.dnsPreset"
        static let nextDNSID = "navaja.family.nextDNSID"
        static let timerEnabled = "navaja.family.timerEnabled"
        static let durationMinutes = "navaja.family.durationMinutes"
        static let expiryAction = "navaja.family.expiryAction"
        static let volumeCeilingEnabled = "navaja.family.volumeCeilingEnabled"
        static let volumeCeilingPercent = "navaja.family.volumeCeilingPercent"
        static let bedtimeDimEnabled = "navaja.family.bedtimeDimEnabled"
        static let bedtimeDimPercent = "navaja.family.bedtimeDimPercent"
        static let grayscaleEnabled = "navaja.family.grayscaleEnabled"
        static let disallowProfileRemoval = "navaja.family.disallowProfileRemoval"
    }

    private struct VisualSnapshot {
        let displayUUID: String?
        let brightness: Double?
        let grayscaleWasEnabled: Bool
    }

    @Published private(set) var isActive = false
    @Published private(set) var secondsRemaining = 0
    @Published private(set) var hasPIN: Bool
    @Published private(set) var statusMessage: String?
    @Published private(set) var warningBanner: String?

    @Published var dnsPreset: FamilyModeCore.DNSPreset {
        didSet { defaults.set(dnsPreset.rawValue, forKey: Keys.dnsPreset) }
    }
    @Published var nextDNSID: String {
        didSet { defaults.set(nextDNSID, forKey: Keys.nextDNSID) }
    }
    @Published var disallowProfileRemoval: Bool {
        didSet { defaults.set(disallowProfileRemoval, forKey: Keys.disallowProfileRemoval) }
    }
    @Published var timerEnabled: Bool {
        didSet { defaults.set(timerEnabled, forKey: Keys.timerEnabled) }
    }
    @Published var durationMinutes: Int {
        didSet {
            let clamped = min(max(durationMinutes, 5), 240)
            if durationMinutes != clamped { durationMinutes = clamped }
            defaults.set(durationMinutes, forKey: Keys.durationMinutes)
        }
    }
    @Published var expiryAction: FamilyModeCore.ExpiryAction {
        didSet { defaults.set(expiryAction.rawValue, forKey: Keys.expiryAction) }
    }
    @Published var volumeCeilingEnabled: Bool {
        didSet { defaults.set(volumeCeilingEnabled, forKey: Keys.volumeCeilingEnabled) }
    }
    @Published var volumeCeilingPercent: Int {
        didSet {
            let clamped = min(max(volumeCeilingPercent, 20), 100)
            if volumeCeilingPercent != clamped { volumeCeilingPercent = clamped }
            defaults.set(volumeCeilingPercent, forKey: Keys.volumeCeilingPercent)
            if isActive && volumeCeilingEnabled { clampCurrentOutputVolume() }
        }
    }
    @Published var bedtimeDimEnabled: Bool {
        didSet { defaults.set(bedtimeDimEnabled, forKey: Keys.bedtimeDimEnabled) }
    }
    @Published var bedtimeDimPercent: Int {
        didSet {
            let clamped = min(max(bedtimeDimPercent, 15), 80)
            if bedtimeDimPercent != clamped { bedtimeDimPercent = clamped }
            defaults.set(bedtimeDimPercent, forKey: Keys.bedtimeDimPercent)
        }
    }
    @Published var grayscaleEnabled: Bool {
        didSet { defaults.set(grayscaleEnabled, forKey: Keys.grayscaleEnabled) }
    }

    private let defaults = UserDefaults.standard
    private var timerTask: Task<Void, Never>?
    private var visualSnapshot: VisualSnapshot?
    private var watchedDeviceID: AudioDeviceID?
    private var volumeListenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock?
    private var failedPINAttempts = 0
    private var pinLockouts = 0
    private var pinLockedUntil: Date?

    private init() {
        self.hasPIN = defaults.string(forKey: Keys.pinHash) != nil
        self.dnsPreset = defaults.string(forKey: Keys.dnsPreset).flatMap(FamilyModeCore.DNSPreset.init(rawValue:)) ?? .cloudflareFamily
        self.nextDNSID = defaults.string(forKey: Keys.nextDNSID) ?? ""
        self.disallowProfileRemoval = defaults.object(forKey: Keys.disallowProfileRemoval) as? Bool ?? true
        self.timerEnabled = defaults.object(forKey: Keys.timerEnabled) as? Bool ?? true
        let savedDuration = defaults.integer(forKey: Keys.durationMinutes)
        self.durationMinutes = savedDuration == 0 ? 30 : min(max(savedDuration, 5), 240)
        self.expiryAction = defaults.string(forKey: Keys.expiryAction).flatMap(FamilyModeCore.ExpiryAction.init(rawValue:)) ?? .lockScreen
        self.volumeCeilingEnabled = defaults.object(forKey: Keys.volumeCeilingEnabled) as? Bool ?? true
        let savedCeiling = defaults.integer(forKey: Keys.volumeCeilingPercent)
        self.volumeCeilingPercent = savedCeiling == 0 ? 70 : min(max(savedCeiling, 20), 100)
        self.bedtimeDimEnabled = defaults.bool(forKey: Keys.bedtimeDimEnabled)
        let savedDim = defaults.integer(forKey: Keys.bedtimeDimPercent)
        self.bedtimeDimPercent = savedDim == 0 ? 35 : min(max(savedDim, 15), 80)
        self.grayscaleEnabled = defaults.bool(forKey: Keys.grayscaleEnabled)
    }

    // MARK: - Parent PIN

    func setPIN(_ pin: String) -> Bool {
        guard let hash = FamilyModeCore.hashPIN(pin) else {
            statusMessage = String(localized: "Use at least 4 characters.")
            return false
        }
        defaults.set(hash, forKey: Keys.pinHash)
        hasPIN = true
        statusMessage = String(localized: "Parent PIN saved.")
        return true
    }

    func verifyPIN(_ pin: String) -> Bool {
        guard let stored = defaults.string(forKey: Keys.pinHash) else { return true }
        if let pinLockedUntil, Date() < pinLockedUntil {
            statusMessage = String(localized: "Too many wrong PINs. Wait a while, then try again.")
            return false
        }
        let ok = FamilyModeCore.verifyPIN(pin, against: stored)
        if ok {
            failedPINAttempts = 0
            pinLockouts = 0
            pinLockedUntil = nil
        } else {
            failedPINAttempts += 1
            if failedPINAttempts >= 5 {
                // Half a minute, then twice as long each time: a short PIN must not be guessable.
                pinLockedUntil = Date().addingTimeInterval(FamilyModeCore.pinWait(lockouts: pinLockouts))
                pinLockouts += 1
                failedPINAttempts = 0
            }
        }
        return ok
    }

    func removePIN(currentPIN: String) -> Bool {
        guard verifyPIN(currentPIN) else {
            statusMessage = String(localized: "Incorrect parent PIN.")
            return false
        }
        defaults.removeObject(forKey: Keys.pinHash)
        hasPIN = false
        statusMessage = String(localized: "Parent PIN removed.")
        return true
    }

    // MARK: - Lifecycle

    func start(displays: [DisplayInfo]) {
        guard !isActive else { return }
        isActive = true
        warningBanner = nil

        let builtin = displays.first(where: { $0.isBuiltin })
        visualSnapshot = VisualSnapshot(
            displayUUID: builtin?.displayUUID,
            brightness: builtin.map { min(max($0.brightness, 0), 100) },
            grayscaleWasEnabled: GrayscaleService.shared.isEnabled
        )

        if bedtimeDimEnabled, let builtin, builtin.brightness > Double(bedtimeDimPercent) {
            let target = Double(bedtimeDimPercent)
            Task { @MainActor in
                await BrightnessService.shared.setBrightness(target, for: builtin, isAutoAdjust: false)
            }
        }
        if grayscaleEnabled, GrayscaleService.shared.isSupported {
            GrayscaleService.shared.setEnabled(true)
        }
        if volumeCeilingEnabled {
            startVolumeGuard()
        }
        if timerEnabled {
            secondsRemaining = durationMinutes * 60
            startCountdown()
        } else {
            secondsRemaining = 0
        }

        statusMessage = timerEnabled
            ? String(localized: "Family Mode is on for \(durationMinutes) minutes.")
            : String(localized: "Family Mode on.")
    }

    @discardableResult
    func stop(pin: String = "", displays: [DisplayInfo]) -> Bool {
        guard isActive else { return true }
        if hasPIN && !verifyPIN(pin) {
            statusMessage = String(localized: "Incorrect parent PIN.")
            return false
        }

        timerTask?.cancel()
        timerTask = nil
        stopVolumeGuard()
        isActive = false
        secondsRemaining = 0
        warningBanner = nil

        if let snapshot = visualSnapshot {
            visualSnapshot = nil
            if grayscaleEnabled, GrayscaleService.shared.isSupported {
                GrayscaleService.shared.setEnabled(snapshot.grayscaleWasEnabled)
            }
            if bedtimeDimEnabled,
               let uuid = snapshot.displayUUID,
               let brightness = snapshot.brightness,
               let display = displays.first(where: { $0.displayUUID == uuid }) {
                Task { @MainActor in
                    await BrightnessService.shared.setBrightness(brightness, for: display, isAutoAdjust: false)
                }
            }
        }

        statusMessage = String(localized: "Family Mode is off. Your settings are back.")
        return true
    }

    @discardableResult
    func extendTimer(minutes: Int, pin: String = "") -> Bool {
        guard isActive, timerEnabled else { return false }
        if hasPIN && !verifyPIN(pin) {
            statusMessage = String(localized: "Incorrect parent PIN.")
            return false
        }
        secondsRemaining += max(minutes, 1) * 60
        warningBanner = nil
        statusMessage = String(localized: "Added \(minutes) minutes.")
        return true
    }

    // MARK: - DNS & .mobileconfig

    func applySelectedDNS() {
        let picker = DNSPickerService.shared
        switch dnsPreset {
        case .cloudflareFamily:
            if let provider = DNSPickerService.presets.first(where: { $0.id == "cloudflare-family" }) {
                picker.apply(provider)
                statusMessage = String(localized: "Switching to Cloudflare Family.")
            }
        case .ciraFamily:
            if let provider = DNSPickerService.presets.first(where: { $0.id == "cira-family" }) {
                picker.apply(provider)
                statusMessage = String(localized: "Switching to Canadian Shield Family.")
            }
        case .nextDNS:
            guard let clean = FamilyModeCore.sanitizedNextDNSID(nextDNSID) else {
                statusMessage = String(localized: "Enter a NextDNS profile ID: 3 to 12 letters and numbers.")
                return
            }
            picker.nextDNSProfileID = clean
            if let provider = DNSPickerService.presets.first(where: { $0.isNextDNS }) {
                picker.apply(provider)
                statusMessage = String(localized: "Opened the NextDNS profile \(clean).")
            }
        }
    }

    func exportMobileConfig() {
        let data: Data
        do {
            data = try FamilyModeCore.generateMobileConfig(
                preset: dnsPreset,
                nextDNSID: nextDNSID,
                disallowRemoval: disallowProfileRemoval
            )
        } catch FamilyModeCore.MobileConfigError.invalidNextDNSID {
            statusMessage = String(localized: "Enter a NextDNS profile ID: 3 to 12 letters and numbers.")
            return
        } catch {
            statusMessage = String(localized: "Could not make the profile.")
            return
        }

        let panel = NSSavePanel()
        panel.title = String(localized: "Save DNS Profile")
        panel.nameFieldStringValue = "Navaja-\(dnsPreset.rawValue).mobileconfig"
        panel.allowedContentTypes = [UTType(filenameExtension: "mobileconfig") ?? .propertyList]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            statusMessage = String(localized: "Saved \(url.lastPathComponent). Double-click it, then install it in System Settings > Profiles from an administrator account.")
        } catch {
            statusMessage = String(localized: "Could not save the profile: \(error.localizedDescription)")
        }
    }

    // MARK: - Countdown & Expiry

    private func startCountdown() {
        timerTask?.cancel()
        timerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.isActive, self.timerEnabled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, self.isActive else { break }
                let previous = self.secondsRemaining
                let next = max(previous - 1, 0)
                self.secondsRemaining = next
                if let warning = FamilyModeCore.warningMilestone(previousSeconds: previous, currentSeconds: next) {
                    self.warningBanner = warning
                }
                if next == 0 {
                    self.triggerExpiry()
                    break
                }
            }
        }
    }

    private func triggerExpiry() {
        let action = expiryAction
        statusMessage = action == .lockScreen ? String(localized: "Time's up. Locking the screen.") : String(localized: "Time's up. Logging out.")
        warningBanner = String(localized: "Session ended.")
        Task.detached(priority: .userInitiated) {
            switch action {
            case .lockScreen:
                Self.lockScreen()
            case .logOut:
                Self.logOutUser()
            }
        }
    }

    nonisolated private static func lockScreen() {
        let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY)
        if let handle, let sym = dlsym(handle, "SACLockScreenImmediate") {
            typealias LockFn = @convention(c) () -> Void
            let fn = unsafeBitCast(sym, to: LockFn.self)
            fn()
            dlclose(handle)
            return
        }
        if let handle { dlclose(handle) }
        runProcess("/usr/bin/pmset", arguments: ["displaysleepnow"])
    }

    nonisolated private static func logOutUser() {
        runProcess("/usr/bin/osascript", arguments: ["-e", "tell application \"System Events\" to log out"])
    }

    nonisolated private static func runProcess(_ path: String, arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
        process.waitUntilExit()
    }

    // MARK: - CoreAudio Volume Ceiling (only active while Family Mode is on)

    private func startVolumeGuard() {
        stopVolumeGuard()
        attachVolumeListenerToCurrentDefault()

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.isActive, self.volumeCeilingEnabled else { return }
                self.attachVolumeListenerToCurrentDefault()
            }
        }
        defaultDeviceListenerBlock = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
    }

    private func attachVolumeListenerToCurrentDefault() {
        detachVolumeListener()
        guard let deviceID = defaultOutputDeviceID() else { return }
        watchedDeviceID = deviceID
        clampCurrentOutputVolume()

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.clampCurrentOutputVolume()
            }
        }
        volumeListenerBlock = block
        AudioObjectAddPropertyListenerBlock(deviceID, &address, DispatchQueue.main, block)
    }

    private func detachVolumeListener() {
        if let deviceID = watchedDeviceID, let block = volumeListenerBlock {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(deviceID, &address, DispatchQueue.main, block)
        }
        watchedDeviceID = nil
        volumeListenerBlock = nil
    }

    private func stopVolumeGuard() {
        detachVolumeListener()
        if let block = defaultDeviceListenerBlock {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, block)
        }
        defaultDeviceListenerBlock = nil
    }

    private func clampCurrentOutputVolume() {
        guard isActive, volumeCeilingEnabled, let deviceID = watchedDeviceID else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var current: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &current) == noErr else { return }
        let ceiling = Float(volumeCeilingPercent) / 100.0
        let clamped = FamilyModeCore.clampVolume(current, ceiling: ceiling)
        guard current > clamped + 0.005 else { return }
        var target = Float32(clamped)
        AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &target)
    }

    private func defaultOutputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != kAudioObjectUnknown else {
            return nil
        }
        return deviceID
    }
}
