import CoreAudio
import Foundation

/// Opt-in CoreAudio microphone-in-use monitor (OverSight-inspired).
/// Off by default with zero background cost. Does NOT record audio and requires zero Microphone permission —
/// it only reads `kAudioDevicePropertyDeviceIsRunningSomewhere` on the default input device.
@MainActor
final class MicCameraMonitorService: ObservableObject {
    static let shared = MicCameraMonitorService()

    struct Event: Identifiable, Sendable {
        let id = UUID()
        let timestamp: Date
        let message: String
    }

    @Published var isEnabled: Bool = false {
        didSet {
            if isEnabled {
                startMonitoring()
            } else {
                stopMonitoring()
            }
        }
    }
    @Published private(set) var isMicInUse = false
    @Published private(set) var events: [Event] = []

    private var monitoredDeviceID: AudioDeviceID = 0
    private var defaultInputListener: AudioObjectPropertyListenerBlock?
    private var runningListener: AudioObjectPropertyListenerBlock?

    private init() {}

    func clearLog() {
        events.removeAll()
    }

    private func startMonitoring() {
        stopMonitoring()
        attachDefaultInputListener()
        attachRunningListener(for: Self.defaultInputDeviceID())
        let active = Self.isDeviceRunning(monitoredDeviceID)
        isMicInUse = active
        log(active ? String(localized: "Started. The microphone is on.") : String(localized: "Started. The microphone is off."))
    }

    private func stopMonitoring() {
        detachRunningListener()
        detachDefaultInputListener()
        isMicInUse = false
    }

    private func attachDefaultInputListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.isEnabled else { return }
                let newID = Self.defaultInputDeviceID()
                if newID != self.monitoredDeviceID {
                    self.attachRunningListener(for: newID)
                    self.updateRunningState()
                }
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
        if status == noErr {
            defaultInputListener = block
        } else {
            defaultInputListener = nil
            log(String(localized: "Could not watch for a new microphone. (Error \(String(status)))"))
        }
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

    private func attachRunningListener(for deviceID: AudioDeviceID) {
        detachRunningListener()
        guard deviceID != 0 else {
            monitoredDeviceID = 0
            return
        }
        monitoredDeviceID = deviceID
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.isEnabled else { return }
                self.updateRunningState()
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(deviceID, &address, DispatchQueue.main, block)
        if status == noErr {
            runningListener = block
        } else {
            runningListener = nil
            monitoredDeviceID = 0
            log(String(localized: "Could not watch the microphone. (Error \(String(status)))"))
        }
    }

    private func detachRunningListener() {
        guard monitoredDeviceID != 0, let block = runningListener else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(monitoredDeviceID, &address, DispatchQueue.main, block)
        runningListener = nil
    }

    private func updateRunningState() {
        let active = Self.isDeviceRunning(monitoredDeviceID)
        guard active != isMicInUse else { return }
        isMicInUse = active
        log(active ? String(localized: "Microphone became active.") : String(localized: "Microphone released."))
    }

    private func log(_ message: String) {
        events.insert(Event(timestamp: Date(), message: message), at: 0)
        if events.count > 20 {
            events.removeLast(events.count - 20)
        }
    }

    private nonisolated static func defaultInputDeviceID() -> AudioDeviceID {
        var deviceID = AudioDeviceID(0)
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

    nonisolated static func isMicrophoneRunning() -> Bool { isDeviceRunning(defaultInputDeviceID()) }

    private nonisolated static func isDeviceRunning(_ deviceID: AudioDeviceID) -> Bool {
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
}
