import AudioToolbox
import CoreAudio

/// The volume macOS itself sets on the current output, 0...100.
enum SystemVolume {
    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        HAL.address(selector, kAudioObjectPropertyScopeOutput)
    }

    private static func canSet(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = address(selector), settable: DarwinBoolean = false
        return AudioObjectHasProperty(device, &address) && AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private static func read<T: BitwiseCopyable>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ start: T) -> T? {
        var address = address(selector), value = start, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<T: BitwiseCopyable>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: T) {
        var address = address(selector), value = value
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }

    /// nil where macOS has no volume of its own, such as HDMI.
    static var device: AudioObjectID? {
        HAL.defaultOutput.flatMap { canSet($0, kAudioHardwareServiceDeviceProperty_VirtualMainVolume) ? $0 : nil }
    }

    static func level(of device: AudioObjectID) -> Double {
        Double(read(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)) ?? 0) * 100
    }

    static func isMuted(_ device: AudioObjectID) -> Bool { read(device, kAudioDevicePropertyMute, UInt32(0)) == 1 }

    static func canMute(_ device: AudioObjectID) -> Bool { canSet(device, kAudioDevicePropertyMute) }

    /// Changes the volume and leaves mute as it is.
    static func setLevel(_ level: Double, on device: AudioObjectID) {
        write(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(min(max(level, 0), 100) / 100))
    }

    static func set(_ level: Double, muted: Bool, on device: AudioObjectID) {
        write(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(min(max(level, 0), 100) / 100))
        if canMute(device) { write(device, kAudioDevicePropertyMute, UInt32(muted ? 1 : 0)) }
    }
}
