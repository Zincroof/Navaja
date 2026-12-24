import AVFoundation

/// Writes pictures and sound into one video file as they come. Everything happens on `queue`.
final class RecordingWriter: @unchecked Sendable {
    enum Track { case sound, microphone }
    enum Problem: LocalizedError {
        case nothing
        var errorDescription: String? { String(localized: "Nothing was recorded.") }
    }

    let url: URL
    let queue = DispatchQueue(label: "navaja.recording", qos: .userInitiated)
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private var sounds: [Track: AVAssetWriterInput] = [:]
    private var last: CMSampleBuffer?
    private var isDone = false

    init(url: URL, pixels: (width: Int, height: Int), framesPerSecond: Int, tracks: [Track]) throws {
        self.url = url
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: RecordingPlan.usesHEVC(pixels) ? AVVideoCodecType.hevc : .h264, AVVideoWidthKey: pixels.width, AVVideoHeightKey: pixels.height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: RecordingPlan.bitRate(pixels, framesPerSecond: framesPerSecond),
                                              AVVideoExpectedSourceFrameRateKey: framesPerSecond, AVVideoMaxKeyFrameIntervalDurationKey: 2]
        ])
        video.expectsMediaDataInRealTime = true
        writer.add(video)
        for track in tracks {
            let channels = track == .sound ? 2 : 1
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000,
                                                                              AVNumberOfChannelsKey: channels, AVEncoderBitRateKey: 80_000 * channels])
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            sounds[track] = input
        }
        guard writer.startWriting() else { throw writer.error ?? Problem.nothing }
    }

    /// Call on `queue`.
    func add(picture: CMSampleBuffer) {
        let time = picture.presentationTimeStamp
        guard !isDone, writer.status == .writing, time.isNumeric else { return }
        if let last { guard time > last.presentationTimeStamp else { return } } else { writer.startSession(atSourceTime: time) }
        if video.isReadyForMoreMediaData, video.append(picture) { last = picture }
    }

    /// Call on `queue`. Sound from before the first picture is left out.
    func add(sound: CMSampleBuffer, to track: Track) {
        guard !isDone, last != nil, writer.status == .writing, let input = sounds[track], input.isReadyForMoreMediaData else { return }
        input.append(sound)
    }

    func finish(at time: CMTime = CMClockGetTime(CMClockGetHostTimeClock())) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            end(at: time) { done.resume(with: $0) }
        }
    }

    /// For when the app quits: waits a moment for the file to be complete.
    func finishNow() {
        let wait = DispatchSemaphore(value: 0)
        end(at: CMClockGetTime(CMClockGetHostTimeClock())) { _ in wait.signal() }
        _ = wait.wait(timeout: .now() + 4)
    }

    private func end(at time: CMTime, _ done: @escaping @Sendable (Result<Void, any Error>) -> Void) {
        queue.async { [self] in
            guard !isDone, writer.status == .writing, let last else {
                let error = writer.error ?? Problem.nothing
                if !isDone { writer.cancelWriting() }
                isDone = true
                return done(.failure(error))
            }
            isDone = true
            // Pictures come only when something changes, so the last one stands until the end.
            if time > last.presentationTimeStamp, video.isReadyForMoreMediaData,
               let copy = try? CMSampleBuffer(copying: last, withNewTiming: [CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)]) {
                video.append(copy)
            }
            self.last = nil
            ([video] + sounds.values).forEach { $0.markAsFinished() }
            writer.finishWriting { [self] in
                done(writer.status == .completed ? .success(()) : .failure(writer.error ?? Problem.nothing))
            }
        }
    }
}
