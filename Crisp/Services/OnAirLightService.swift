import CoreAudio
import Foundation

/// Turns a connected Logitech RGB / external keyboard into a live "ON AIR" indicator whenever
/// the microphone is active.
///
/// Strictly opt-in and dormant at launch: registers zero CoreAudio listeners and zero timers
/// until enabled. Uses CoreAudio's `kAudioDevicePropertyDeviceIsRunningSomewhere` and
/// `kAudioDevicePropertyMute` — requires zero Microphone permission and never records audio.
@MainActor
final class OnAirLightService: ObservableObject {
    static let shared = OnAirLightService()

    @Published var config: OnAirLightConfig {
        didSet {
            guard config != oldValue else { return }
            save()
            if config.isEnabled != oldValue.isEnabled {
                if config.isEnabled {
                    startMonitoring()
                } else {
                    stopMonitoring()
                }
            } else {
                syncLighting()
            }
        }
    }

    @Published private(set) var isMicInUse = false
    @Published private(set) var isMicMuted = false
    @Published private(set) var isTesting = false

    var isOnAir: Bool {
        OnAirLightCore.resolveOverride(
            config: config,
            isMicInUse: isMicInUse,
            isMicMuted: isMicMuted,
            isTesting: isTesting,
            supportedEffects: ExternalKeyboardLightService.shared.effects
        ) != nil
    }

    private static let storageKey = "navaja.onAirLight.config"
    private var monitoredDeviceID: AudioDeviceID = 0
    private var defaultInputListener: AudioObjectPropertyListenerBlock?
    private var runningListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var testTask: Task<Void, Never>?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode(OnAirLightConfig.self, from: data) {
            self.config = saved
        } else {
            self.config = OnAirLightConfig()
        }
        if config.isEnabled {
            startMonitoring()
        }
    }

    /// Briefly previews the ON AIR light on the keyboard for 2.5 seconds.
    func triggerTestPulse() {
        testTask?.cancel()
        isTesting = true
        ExternalKeyboardLightService.shared.setOnAirEnabled(true)
        syncLighting()
        testTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.isTesting = false
            ExternalKeyboardLightService.shared.setOnAirEnabled(self.config.isEnabled)
            self.syncLighting()
        }
    }

    func stopOnQuit() {
        testTask?.cancel()
        testTask = nil
        isTesting = false
        detachDeviceListeners()
        detachDefaultInputListener()
        isMicInUse = false
        isMicMuted = false
        ExternalKeyboardLightService.shared.setOnAirOverride(nil)
        ExternalKeyboardLightService.shared.setOnAirEnabled(false)
    }

    /// Called by `ExternalKeyboardLightService` when a keyboard connects or its capabilities load.
    func reapplyIfNeeded() {
        guard config.isEnabled || isTesting else { return }
        syncLighting()
    }

    /// Re-queries CoreAudio after system wake in case device state changed while asleep.
    func refreshOnWake() {
        guard config.isEnabled else { return }
        let currentID = Self.defaultInputDeviceID()
        if currentID != monitoredDeviceID {
            attachDeviceListeners(for: currentID)
        }
        refreshMicState()
    }

    // MARK: - Monitoring

    private func startMonitoring() {
        detachDeviceListeners()
        detachDefaultInputListener()
        ExternalKeyboardLightService.shared.setOnAirEnabled(true)
        attachDefaultInputListener()
        attachDeviceListeners(for: Self.defaultInputDeviceID())
        refreshMicState()
    }

    private func stopMonitoring() {
        testTask?.cancel()
        testTask = nil
        isTesting = false
        detachDeviceListeners()
        detachDefaultInputListener()
        isMicInUse = false
        isMicMuted = false
        ExternalKeyboardLightService.shared.setOnAirOverride(nil)
        ExternalKeyboardLightService.shared.setOnAirEnabled(false)
    }

    private func refreshMicState() {
        isMicInUse = Self.isDeviceRunning(monitoredDeviceID)
        isMicMuted = Self.isDeviceMuted(monitoredDeviceID)
        syncLighting()
    }

    private func syncLighting() {
        let keyboard = ExternalKeyboardLightService.shared
        let override = OnAirLightCore.resolveOverride(
            config: config,
            isMicInUse: isMicInUse,
            isMicMuted: isMicMuted,
            isTesting: isTesting,
            supportedEffects: keyboard.effects
        )
        keyboard.setOnAirOverride(override)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    // MARK: - CoreAudio Listeners

    private func attachDefaultInputListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.config.isEnabled else { return }
                let newID = Self.defaultInputDeviceID()
                if newID != self.monitoredDeviceID {
                    self.attachDeviceListeners(for: newID)
                }
                self.refreshMicState()
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
        defaultInputListener = (status == noErr) ? block : nil
    }

    private func detachDefaultInputListener() {
        guard let block = defaultInputListener else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
        defaultInputListener = nil
    }

    private func attachDeviceListeners(for deviceID: AudioDeviceID) {
        detachDeviceListeners()
        monitoredDeviceID = deviceID
        guard deviceID != 0 else { return }

        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let runBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.config.isEnabled else { return }
                self.refreshMicState()
            }
        }
        if AudioObjectAddPropertyListenerBlock(deviceID, &runningAddress, DispatchQueue.main, runBlock) == noErr {
            runningListener = runBlock
        }

        var muteAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &muteAddress) {
            let mBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, self.config.isEnabled else { return }
                    self.refreshMicState()
                }
            }
            if AudioObjectAddPropertyListenerBlock(deviceID, &muteAddress, DispatchQueue.main, mBlock) == noErr {
                muteListener = mBlock
            }
        }
    }

    private func detachDeviceListeners() {
        guard monitoredDeviceID != 0 else { return }
        if let block = runningListener {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(monitoredDeviceID, &address, DispatchQueue.main, block)
            runningListener = nil
        }
        if let block = muteListener {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(monitoredDeviceID, &address, DispatchQueue.main, block)
            muteListener = nil
        }
        monitoredDeviceID = 0
    }

    // MARK: - CoreAudio Queries

    private static func defaultInputDeviceID() -> AudioDeviceID {
        var deviceID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : 0
    }

    private static func isDeviceRunning(_ deviceID: AudioDeviceID) -> Bool {
        guard deviceID != 0 else { return false }
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &running)
        return status == noErr && running != 0
    }

    private static func isDeviceMuted(_ deviceID: AudioDeviceID) -> Bool {
        guard deviceID != 0 else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted)
        return status == noErr && muted != 0
    }
}
