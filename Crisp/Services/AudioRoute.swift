import AudioToolbox
import CoreAudio
import Foundation

/// Reads and writes of Core Audio's properties.
enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func value<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ start: T) -> T? {
        var address = address(selector), value = start, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func list(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                     _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var address = address(selector, scope), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static var defaultOutput: AudioObjectID? {
        value(system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)).flatMap { $0 == 0 ? nil : $0 }
    }

    static func process(_ pid: pid_t) -> AudioObjectID? {
        var address = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = pid, object = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object) == noErr,
              object != 0 else { return nil }
        return object
    }
}

/// What happens to the sound of one route. The audio thread reads it without waiting, so it
/// is plain memory made once: levels are single words, and the filters are written to the
/// copy not in use, which then becomes the one in use.
final class SoundProcessor: @unchecked Sendable {
    private struct State { var z1 = 0.0, z2 = 0.0 }

    /// The level, the left side, the right side, and how much of it is mono.
    private let target = UnsafeMutablePointer<Float>.allocate(capacity: 4)
    private let filters = UnsafeMutablePointer<Biquad>.allocate(capacity: 2 * SoundProfile.mostBands)
    private let counts = UnsafeMutablePointer<Int32>.allocate(capacity: 2)
    private let current = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private let flags = UnsafeMutablePointer<Int32>.allocate(capacity: 2)
    /// Only the audio thread touches these two.
    private let state = UnsafeMutablePointer<State>.allocate(capacity: 2 * SoundProfile.mostBands)
    private let gain = UnsafeMutablePointer<Float>.allocate(capacity: 4)

    init() {
        target.initialize(repeating: 1, count: 4)
        target[3] = 0
        gain.initialize(from: target, count: 4)
        gain[0] = 0
        filters.initialize(repeating: Biquad(), count: 2 * SoundProfile.mostBands)
        counts.initialize(repeating: 0, count: 2)
        current.initialize(to: 0)
        flags.initialize(repeating: 0, count: 2)
        state.initialize(repeating: State(), count: 2 * SoundProfile.mostBands)
    }

    deinit {
        target.deallocate(); filters.deallocate(); counts.deallocate(); current.deallocate()
        flags.deallocate(); state.deallocate(); gain.deallocate()
    }

    /// Set once the original is silenced: until then this route stays silent itself.
    var isLive: Bool {
        get { flags[0] != 0 }
        set { flags[0] = newValue ? 1 : 0 }
    }
    private(set) var hasHeardSound: Bool {
        get { flags[1] != 0 }
        set { flags[1] = newValue ? 1 : 0 }
    }

    /// `balance`: from -1, only the left side, to 1, only the right.
    func set(gain level: Float, profile: SoundProfile, rate: Double, isMono: Bool = false, balance: Double = 0) {
        target[1] = Float(min(1, max(0, 1 - balance)))
        target[2] = Float(min(1, max(0, 1 + balance)))
        target[3] = isMono ? 1 : 0
        target[0] = level * Float(pow(10, profile.preamp / 20))
        let next = 1 - current.pointee, bands = profile.bands.prefix(SoundProfile.mostBands)
        let start = Int(next) * SoundProfile.mostBands
        for (index, band) in bands.enumerated() { filters[start + index] = Biquad(band, rate: rate) }
        counts[Int(next)] = Int32(bands.count)
        current.pointee = next
    }

    /// On the audio thread: no allocation, no locks.
    func render(_ input: UnsafePointer<AudioBufferList>, _ output: UnsafeMutablePointer<AudioBufferList>) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outputs { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
        // The device's own inputs come first, the tap last.
        guard let tap = inputs.last, let source = tap.mData?.assumingMemoryBound(to: Float.self), tap.mNumberChannels > 0,
              let first = outputs.first, first.mNumberChannels > 0, let left = first.mData?.assumingMemoryBound(to: Float.self) else { return }
        let width = Int(tap.mNumberChannels), frames = Int(tap.mDataByteSize) / 4 / width
        if !hasHeardSound {
            for at in 0..<(frames * width) where abs(source[at]) > 0.000_01 {
                hasHeardSound = true
                break
            }
        }
        guard isLive else { return }
        let wide = Int(first.mNumberChannels), count = min(frames, Int(first.mDataByteSize) / 4 / wide)
        guard count > 0 else { return }
        // One stream with both channels, or a stream for each.
        var right: UnsafeMutablePointer<Float>?
        var rightStep = wide
        if wide > 1 {
            right = left + 1
        } else if outputs.count > 1, outputs[1].mNumberChannels > 0, Int(outputs[1].mDataByteSize) >= count * 4 * Int(outputs[1].mNumberChannels) {
            right = outputs[1].mData?.assumingMemoryBound(to: Float.self)
            rightStep = Int(outputs[1].mNumberChannels)
        }
        let set = Int(current.pointee), bands = Int(counts[set])
        let active = filters + set * SoundProfile.mostBands
        // The levels glide over one buffer, so a moving slider does not crackle.
        var level = gain[0], leftSide = gain[1], rightSide = gain[2], mono = gain[3]
        let goal = (target[0], target[1], target[2], target[3]), share = 1 / Float(count)
        let step = ((goal.0 - level) * share, (goal.1 - leftSide) * share, (goal.2 - rightSide) * share, (goal.3 - mono) * share)
        for frame in 0..<count {
            level += step.0; leftSide += step.1; rightSide += step.2; mono += step.3
            let l = filter(source[frame * width], 0, active, bands)
            let r = width > 1 ? filter(source[frame * width + 1], 1, active, bands) : l
            if let right {
                let half = (r - l) * 0.5 * mono
                left[frame * wide] = SoundGain.limited((l + half) * level * leftSide)
                right[frame * rightStep] = SoundGain.limited((r - half) * level * rightSide)
            } else {  // one speaker has no sides
                left[frame * wide] = SoundGain.limited((l + r) * 0.5 * level)
            }
        }
        (gain[0], gain[1], gain[2], gain[3]) = goal
    }

    @inline(__always)
    private func filter(_ sample: Float, _ channel: Int, _ active: UnsafeMutablePointer<Biquad>, _ bands: Int) -> Float {
        guard bands > 0 else { return sample }
        var x = Double(sample)
        for band in 0..<bands {
            let memory = state + band * 2 + channel, c = active[band]
            let y = c.b0 * x + memory.pointee.z1
            memory.pointee.z1 = c.b1 * x - c.a1 * y + memory.pointee.z2
            memory.pointee.z2 = c.b2 * x - c.a2 * y
            x = y
        }
        return x.isFinite ? Float(x) : 0
    }
}

/// Takes the sound of some apps (or all but some) and plays it changed on one output.
///
/// The apps are silenced only once their sound has really arrived here, and macOS gives them
/// their sound back by itself when this app stops reading, even after a crash. The order of
/// steps follows MacVolumeMixer (MIT, see ACKNOWLEDGMENTS.md).
@available(macOS 14.2, *)
final class AudioRoute: @unchecked Sendable {
    let processor = SoundProcessor()
    let rate: Double
    private let description: CATapDescription
    private var tap = AudioObjectID(0)
    private var device = AudioObjectID(0)
    private var callback: AudioDeviceIOProcID?
    private(set) var isSilencing = false

    /// `silenceAtOnce` skips the proof, once another route has shown that macOS allows this.
    init?(processes: [AudioObjectID], allExcept: Bool, outputUID: String, rate: Double, silenceAtOnce: Bool) {
        self.rate = rate
        description = allExcept ? CATapDescription(stereoGlobalTapButExcludeProcesses: processes)
            : CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.name = "Navaja"
        description.isPrivate = true
        description.muteBehavior = silenceAtOnce ? .mutedWhenTapped : .unmuted
        isSilencing = silenceAtOnce
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr, tap != 0 else { return nil }
        let parts: [String: Any] = [
            kAudioAggregateDeviceUIDKey: "com.navajaapp.route.\(description.uuid.uuidString)",
            kAudioAggregateDeviceNameKey: "Navaja",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true
            ]]
        ]
        processor.isLive = silenceAtOnce
        guard AudioHardwareCreateAggregateDevice(parts as CFDictionary, &device) == noErr, device != 0,
              Self.listen(device, processor, &callback) == noErr, AudioDeviceStart(device, callback) == noErr else {
            stop()
            return nil
        }
    }

    /// Outside any actor: Core Audio calls the block on its own thread.
    private static func listen(_ device: AudioObjectID, _ processor: SoundProcessor, _ callback: inout AudioDeviceIOProcID?) -> OSStatus {
        AudioDeviceCreateIOProcIDWithBlock(&callback, device, nil) { @Sendable _, input, _, output, _ in
            processor.render(input, output)
        }
    }

    /// The apps' own sound off, this route's on.
    func silenceOriginal() -> Bool {
        guard !isSilencing else { return true }
        description.muteBehavior = .mutedWhenTapped
        var address = HAL.address(kAudioTapPropertyDescription), value = description
        let status = withUnsafePointer(to: &value) {
            AudioObjectSetPropertyData(tap, &address, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), $0)
        }
        guard status == noErr else { return false }
        isSilencing = true
        processor.isLive = true
        return true
    }

    func stop() {
        if device != 0 {
            if let callback {
                AudioDeviceStop(device, callback)
                AudioDeviceDestroyIOProcID(device, callback)
            }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        (device, tap, callback) = (0, 0, nil)
    }

    deinit { stop() }
}
