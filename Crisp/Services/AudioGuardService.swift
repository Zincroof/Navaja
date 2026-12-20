import CoreAudio
import Foundation

/// Opt-in headphone disconnect guard: when the default output switches from headphones,
/// Bluetooth, or USB audio to built-in speakers, immediately mutes the built-in speakers
/// so audio never blasts out unexpectedly in a café or office.
/// Zero cost when off: no CoreAudio listener is registered until enabled.
/// CoreAudio reads/writes stay on the listener queue so a slow device never stalls the UI.
@MainActor
final class AudioGuardService: ObservableObject {
    static let shared = AudioGuardService()

    private static let enabledKey = "navaja.audioGuard.enabled"

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { startListening() } else { stopListening() }
        }
    }

    private var listenerBlock: AudioObjectPropertyListenerBlock?
    private let listenerQueue = DispatchQueue(label: "com.navajaapp.audioguard")
    private let state = ListenerState()

    private final class ListenerState: @unchecked Sendable {
        var lastDevice: AudioObjectID?
        var lastTransport: UInt32?
    }

    private init() {
        let enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        self.isEnabled = enabled
        if enabled { startListening() }
    }

    /// Ensures the singleton initializes at launch only when the user previously opted in.
    static func startIfEnabled() {
        if UserDefaults.standard.bool(forKey: enabledKey) {
            _ = shared
        }
    }

    nonisolated private static func transportType(of device: AudioObjectID) -> UInt32? {
        var addr = HAL.address(kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    nonisolated private static func isHeadphoneLike(transport: UInt32?) -> Bool {
        guard let transport else { return false }
        return transport == kAudioDeviceTransportTypeBluetooth
            || transport == kAudioDeviceTransportTypeBluetoothLE
            || transport == kAudioDeviceTransportTypeUSB
            || transport == kAudioDeviceTransportTypeAirPlay
    }

    nonisolated private static func muteBuiltIn(_ device: AudioObjectID) {
        var addr = HAL.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &addr),
              AudioObjectIsPropertySettable(device, &addr, &settable) == noErr,
              settable.boolValue else { return }
        var muted: UInt32 = 1
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muted)
    }

    private func startListening() {
        guard listenerBlock == nil else { return }
        let listenerState = state
        listenerQueue.async {
            let current = HAL.defaultOutput
            listenerState.lastDevice = current
            listenerState.lastTransport = current.flatMap(Self.transportType(of:))
        }

        var addr = HAL.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            let next = HAL.defaultOutput
            let nextTransport = next.flatMap(Self.transportType(of:))
            defer {
                listenerState.lastDevice = next
                listenerState.lastTransport = nextTransport
            }
            guard let next, next != listenerState.lastDevice else { return }
            guard Self.isHeadphoneLike(transport: listenerState.lastTransport),
                  nextTransport == kAudioDeviceTransportTypeBuiltIn else { return }
            Self.muteBuiltIn(next)
        }
        if AudioObjectAddPropertyListenerBlock(HAL.system, &addr, listenerQueue, block) == noErr {
            listenerBlock = block
        }
    }

    private func stopListening() {
        guard let block = listenerBlock else { return }
        var addr = HAL.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectRemovePropertyListenerBlock(HAL.system, &addr, listenerQueue, block)
        listenerBlock = nil
        let listenerState = state
        listenerQueue.async {
            listenerState.lastDevice = nil
            listenerState.lastTransport = nil
        }
    }
}
