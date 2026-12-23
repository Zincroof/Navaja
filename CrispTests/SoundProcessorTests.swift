import CoreAudio
import XCTest

final class SoundProcessorTests: XCTestCase {
    private let frames = 480

    /// Plays a constant stereo sound through the processor and returns its output streams.
    private func play(_ processor: SoundProcessor, _ value: Float, right: Float? = nil, channels: [Int], buffers: Int = 3) -> [[Float]] {
        var source = (0..<frames * 2).map { $0 % 2 == 0 ? value : right ?? value }
        let input = AudioBufferList.allocate(maximumBuffers: 1), output = AudioBufferList.allocate(maximumBuffers: channels.count)
        let streams = channels.map { UnsafeMutableBufferPointer<Float>.allocate(capacity: frames * $0) }
        defer { free(input.unsafeMutablePointer); free(output.unsafeMutablePointer); streams.forEach { $0.deallocate() } }
        for (index, width) in channels.enumerated() {
            streams[index].initialize(repeating: 9)  // left over from before: must not be heard
            output[index] = AudioBuffer(mNumberChannels: UInt32(width), mDataByteSize: UInt32(frames * width * 4), mData: streams[index].baseAddress)
        }
        source.withUnsafeMutableBytes { bytes in
            input[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress)
            for _ in 0..<buffers { processor.render(input.unsafePointer, output.unsafeMutablePointer) }
        }
        return streams.map(Array.init)
    }

    func testStaysSilentUntilTheOriginalIsSilenced() {
        let processor = SoundProcessor()
        XCTAssertEqual(play(processor, 0, channels: [2])[0].max(), 0)
        XCTAssertFalse(processor.hasHeardSound)
        XCTAssertEqual(play(processor, 0.3, channels: [2])[0].max(), 0)
        XCTAssertTrue(processor.hasHeardSound)
    }

    func testChangesTheLevel() {
        let processor = SoundProcessor()
        processor.isLive = true
        processor.set(gain: 2, profile: SoundProfile(), rate: 48000)
        XCTAssertEqual(play(processor, 0.2, channels: [2])[0].last!, 0.4, accuracy: 0.001)
        processor.set(gain: 0, profile: SoundProfile(), rate: 48000)
        XCTAssertEqual(play(processor, 0.2, channels: [2])[0].last!, 0)
        processor.set(gain: 4, profile: SoundProfile(), rate: 48000)
        XCTAssertLessThanOrEqual(play(processor, 1, channels: [2])[0].max()!, 1)
    }

    func testFillsEveryKindOfOutput() {
        let processor = SoundProcessor()
        processor.isLive = true
        XCTAssertEqual(play(processor, 0.2, channels: [1, 1]).map { $0.last! }, [0.2, 0.2])
        XCTAssertEqual(play(processor, 0.2, channels: [1])[0].last!, 0.2, accuracy: 0.001)
        XCTAssertEqual(Array(play(processor, 0.2, channels: [4])[0].suffix(4)), [0.2, 0.2, 0, 0])
    }

    func testAppliesTheProfile() {
        let processor = SoundProcessor()
        processor.isLive = true
        let shelf = SoundProfile(preamp: -6, bands: [SoundBand(kind: .lowShelf, frequency: 1000, gain: 6, q: 0.7)])
        processor.set(gain: 1, profile: shelf, rate: 48000)
        // A constant is the lowest frequency: raised by 6 dB after 6 dB less, so unchanged.
        XCTAssertEqual(play(processor, 0.2, channels: [2], buffers: 10)[0].last!, 0.2, accuracy: 0.002)
    }

    private func sides(_ isMono: Bool, _ balance: Double, channels: [Int] = [2]) -> [Float] {
        let processor = SoundProcessor()
        processor.isLive = true
        processor.set(gain: 1, profile: SoundProfile(), rate: 48000, isMono: isMono, balance: balance)
        let streams = play(processor, 0.4, right: 0.2, channels: channels)
        return streams.count == 1 ? Array(streams[0].suffix(channels[0])) : streams.map { $0.last! }
    }

    private func assert(_ got: [Float], _ wanted: [Float], line: UInt = #line) {
        XCTAssertEqual(got.count, wanted.count, line: line)
        for (a, b) in zip(got, wanted) { XCTAssertEqual(a, b, accuracy: 0.0001, line: line) }
    }

    func testMonoAndBalance() {
        assert(sides(false, 0), [0.4, 0.2])
        assert(sides(true, 0), [0.3, 0.3])
        assert(sides(false, -1), [0.4, 0])
        assert(sides(false, 1), [0, 0.2])
        assert(sides(false, 0.5), [0.2, 0.2])
        // Mono first, then balance: everything in one ear.
        assert(sides(true, 1), [0, 0.3])
        assert(sides(true, -0.5, channels: [1, 1]), [0.3, 0.15])
        // One speaker plays both sides whatever the balance.
        assert(sides(false, 1, channels: [1]), [0.3])
    }

    func testKeepsSoundSettingsSavedBefore() throws {
        var old = OutputSound()
        old.boost = 1.7
        old.profile = .named("My Headphones")
        old.graphic[2] = 4
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json["isMono"] = nil
        json["balance"] = nil
        XCTAssertEqual(try JSONDecoder().decode(OutputSound.self, from: JSONSerialization.data(withJSONObject: json)), old)
        old.isMono = true
        old.balance = -0.4
        XCTAssertEqual(try JSONDecoder().decode(OutputSound.self, from: JSONEncoder().encode(old)), old)
    }
}
