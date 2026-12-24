import CoreAudio
import Foundation

/// Measures how loud the playing app is, for the bars beside the notch. The sound itself goes on
/// unchanged and is not kept. Listens only while something plays and the bars can be seen.
@MainActor
final class SoundBarsService: ObservableObject {
    static let shared = SoundBarsService()

    static var isSupported: Bool { if #available(macOS 14.2, *) { true } else { false } }

    @Published private(set) var bands: SoundBands?
    /// Sound should arrive but none does: macOS withholds it.
    @Published private(set) var seemsBlocked = false

    private var pid: pid_t?
    private var listener: AnyObject?
    private var work: Task<Void, Never>?
    private var watchesOutput = false

    private init() {}

    /// Headphones came or went: listen on the new output.
    private func startAgain() {
        guard let old = pid else { return }
        run(nil)
        run(old)
    }

    /// Once, and for good: Swift cannot take such a listener away again. It does nothing while the bars are off.
    private func watchOutput() {
        guard !watchesOutput else { return }
        watchesOutput = true
        var address = HAL.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(HAL.system, &address, .main) { _, _ in MainActor.assumeIsolated { SoundBarsService.shared.startAgain() } }
    }

    /// nil stops.
    func run(_ new: pid_t?) {
        guard #available(macOS 14.2, *), new != pid else { return }
        pid = new
        work?.cancel()
        (listener as? SoundListener)?.stop()
        (listener, bands) = (nil, nil)
        guard let new else { return }
        watchOutput()
        work = Task {
            // A player opens its output a moment after it says that it plays.
            for wait in [0.3, 1, 3] {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                let processes = Self.processes(of: new)
                guard !processes.isEmpty, let listener = SoundListener(processes) else { continue }
                self.listener = listener
                bands = listener.bands
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                seemsBlocked = !listener.bands.hasHeardSound
                if seemsBlocked {
                    listener.stop()
                    (self.listener, bands) = (nil, nil)
                }
                return
            }
        }
    }

    /// The app and its helpers, as a browser plays from one of those.
    private static func processes(of pid: pid_t) -> [AudioObjectID] {
        let path = SoundService.appPath(of: pid)
        return HAL.list(HAL.system, kAudioHardwarePropertyProcessObjectList).filter { process in
            guard let other = HAL.value(process, kAudioProcessPropertyPID, pid_t(0)), other > 0, other != getpid(),
                  HAL.value(process, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1 else { return false }
            return other == pid || path != nil && SoundService.appPath(of: other) == path
        }
    }
}

@available(macOS 14.2, *)
private final class SoundListener: @unchecked Sendable {
    let bands: SoundBands
    private var tap = AudioObjectID(0)
    private var device = AudioObjectID(0)
    private var callback: AudioDeviceIOProcID?

    init?(_ processes: [AudioObjectID]) {
        guard let output = HAL.defaultOutput, let uid = HAL.string(output, kAudioDevicePropertyDeviceUID) else { return nil }
        bands = SoundBands(rate: HAL.value(output, kAudioDevicePropertyNominalSampleRate, 0.0) ?? 48_000)
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.uuid = UUID()
        description.name = "Navaja"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr, tap != 0 else { return nil }
        let parts: [String: Any] = [
            kAudioAggregateDeviceUIDKey: "com.navajaapp.bars.\(description.uuid.uuidString)",
            kAudioAggregateDeviceNameKey: "Navaja",
            kAudioAggregateDeviceMainSubDeviceKey: uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]
        ]
        guard AudioHardwareCreateAggregateDevice(parts as CFDictionary, &device) == noErr, device != 0,
              Self.listen(device, bands, &callback) == noErr, AudioDeviceStart(device, callback) == noErr else {
            stop()
            return nil
        }
    }

    /// Outside any actor: Core Audio calls the block on its own thread.
    private static func listen(_ device: AudioObjectID, _ bands: SoundBands, _ callback: inout AudioDeviceIOProcID?) -> OSStatus {
        AudioDeviceCreateIOProcIDWithBlock(&callback, device, nil) { @Sendable _, input, _, output, _ in
            for buffer in UnsafeMutableAudioBufferListPointer(output) { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            // The device's own inputs come first, the tap last.
            guard let tap = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).last, tap.mNumberChannels > 0,
                  let samples = tap.mData?.assumingMemoryBound(to: Float.self) else { return }
            bands.take(samples, frames: Int(tap.mDataByteSize) / 4 / Int(tap.mNumberChannels), channels: Int(tap.mNumberChannels))
        }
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
