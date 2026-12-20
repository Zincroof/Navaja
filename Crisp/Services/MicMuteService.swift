import AppKit
import CoreAudio

/// Mutes or unmutes the default macOS input device (microphone) on demand.
/// Zero background polling, zero timers, and no Microphone capture permission needed.
/// CoreAudio calls run off the main actor so a slow audio device never stalls the UI.
@MainActor
final class MicMuteService: ObservableObject {
    static let shared = MicMuteService()

    @Published private(set) var isMuted: Bool = false
    @Published private(set) var isSupported: Bool = false
    private var savedVolume: (device: AudioObjectID, volume: Float32)?
    private var busy = false
    private var pendingTarget: Bool??

    private init() {
        refresh()
    }

    private struct State: Sendable {
        let supported: Bool
        let muted: Bool
        let savedVolume: (device: AudioObjectID, volume: Float32)?
        let didToggle: Bool
        let succeeded: Bool
    }

    nonisolated private static func defaultInput() -> AudioObjectID? {
        HAL.value(HAL.system, kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0))
            .flatMap { $0 == 0 ? nil : $0 }
    }

    nonisolated private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        HAL.address(selector, kAudioObjectPropertyScopeInput)
    }

    nonisolated private static func canSet(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var addr = address(selector), settable: DarwinBoolean = false
        return AudioObjectHasProperty(device, &addr)
            && AudioObjectIsPropertySettable(device, &addr, &settable) == noErr
            && settable.boolValue
    }

    nonisolated private static func read<T: BitwiseCopyable>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ start: T) -> T? {
        var addr = address(selector), value = start, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr ? value : nil
    }

    nonisolated private static func write<T: BitwiseCopyable>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: T) -> Bool {
        var addr = address(selector), value = value
        return AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    nonisolated private static func readState(saved: (device: AudioObjectID, volume: Float32)?) -> State {
        guard let device = defaultInput() else {
            return State(supported: false, muted: false, savedVolume: nil, didToggle: false, succeeded: false)
        }
        let nextSaved = saved?.device == device ? saved : nil
        if canSet(device, kAudioDevicePropertyMute) {
            let muted = read(device, kAudioDevicePropertyMute, UInt32(0)) == 1
            return State(supported: true, muted: muted, savedVolume: nextSaved, didToggle: false, succeeded: true)
        }
        if canSet(device, kAudioDevicePropertyVolumeScalar) {
            let vol = read(device, kAudioDevicePropertyVolumeScalar, Float32(1)) ?? 1
            return State(supported: true, muted: vol <= 0.001, savedVolume: nextSaved, didToggle: false, succeeded: true)
        }
        return State(supported: false, muted: false, savedVolume: nil, didToggle: false, succeeded: false)
    }

    nonisolated private static func performToggle(saved: (device: AudioObjectID, volume: Float32)?, desiredMuted: Bool? = nil) -> State {
        guard let device = defaultInput() else {
            return State(supported: false, muted: false, savedVolume: nil, didToggle: false, succeeded: false)
        }
        if canSet(device, kAudioDevicePropertyMute) {
            let current = read(device, kAudioDevicePropertyMute, UInt32(0)) == 1
            let target = desiredMuted ?? !current
            if current == target {
                return State(supported: true, muted: current, savedVolume: nil, didToggle: false, succeeded: true)
            }
            let ok = write(device, kAudioDevicePropertyMute, UInt32(target ? 1 : 0))
            return State(supported: true, muted: ok ? target : current, savedVolume: nil, didToggle: ok, succeeded: ok)
        }
        if canSet(device, kAudioDevicePropertyVolumeScalar) {
            let current = read(device, kAudioDevicePropertyVolumeScalar, Float32(1)) ?? 1
            let isCurrentlyMuted = current <= 0.001
            let target = desiredMuted ?? !isCurrentlyMuted
            if current == 0 && target {
                return State(supported: true, muted: true, savedVolume: saved?.device == device ? saved : nil, didToggle: false, succeeded: true)
            }
            if !isCurrentlyMuted && !target {
                return State(supported: true, muted: false, savedVolume: nil, didToggle: false, succeeded: true)
            }
            if target {
                let ok = write(device, kAudioDevicePropertyVolumeScalar, Float32(0))
                let nextSaved: (device: AudioObjectID, volume: Float32)? = ok ? (device, current) : (saved?.device == device ? saved : nil)
                return State(supported: true, muted: ok, savedVolume: nextSaved, didToggle: ok, succeeded: ok)
            } else {
                let restore = saved?.device == device ? max(saved!.volume, 0.2) : Float32(1.0)
                let ok = write(device, kAudioDevicePropertyVolumeScalar, restore)
                return State(supported: true, muted: !ok, savedVolume: ok ? nil : saved, didToggle: ok, succeeded: ok)
            }
        }
        return State(supported: false, muted: false, savedVolume: nil, didToggle: false, succeeded: false)
    }

    /// Reads current default input mute state off the main actor.
    func refresh() {
        let saved = savedVolume
        Task.detached(priority: .userInitiated) {
            let state = Self.readState(saved: saved)
            await MainActor.run {
                self.isSupported = state.supported
                self.isMuted = state.muted
                self.savedVolume = state.savedVolume
            }
        }
    }

    /// Toggles microphone mute on the default input device and shows brief OSD feedback.
    func toggle() {
        setMuted(nil)
    }

    /// Sets microphone mute explicitly (or toggles when `target` is nil).
    /// Queues the latest request if another CoreAudio operation is already in flight.
    func setMuted(_ target: Bool?) {
        if busy {
            pendingTarget = .some(target)
            return
        }
        busy = true
        let saved = savedVolume
        Task.detached(priority: .userInitiated) {
            let state = Self.performToggle(saved: saved, desiredMuted: target)
            await MainActor.run {
                self.busy = false
                self.isSupported = state.supported
                self.isMuted = state.muted
                self.savedVolume = state.savedVolume
                if state.didToggle {
                    self.showFeedback(muted: state.muted)
                } else if target == nil {
                    NSSound.beep()
                }
                if let next = self.pendingTarget {
                    self.pendingTarget = nil
                    self.setMuted(next)
                }
            }
        }
    }

    private func showFeedback(muted: Bool) {
        if #available(macOS 26.0, *) {
            let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })
                ?? NSScreen.main
            guard let screen else { return }
            OSDBannerService.shared.show(level: muted ? 0 : 1, image: muted ? .mute : .volume, on: screen)
        }
    }
}
