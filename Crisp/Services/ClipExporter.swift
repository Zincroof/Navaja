import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Saves a part of a video as a smaller video or as a GIF. The video itself stays as it is.
@MainActor
final class ClipExporter: ObservableObject {
    enum Size: String, CaseIterable, Identifiable {
        case same, large, medium, small
        var id: String { rawValue }
        var preset: String {
            switch self {
            case .same: AVAssetExportPresetPassthrough
            case .large: AVAssetExportPreset1920x1080
            case .medium: AVAssetExportPreset1280x720
            case .small: AVAssetExportPreset960x540
            }
        }
    }

    enum Problem: LocalizedError {
        case unreadable, tooLong(Int)
        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "This video cannot be saved like that. Try another size.")
            case .tooLong(let seconds): String(localized: "A GIF can be up to \(seconds) seconds long. Trim the video first.")
            }
        }
    }

    /// From 0 to 1 while it works.
    @Published private(set) var progress: Double?

    func video(_ source: URL, range: CMTimeRange?, size: Size, to target: URL) async throws {
        guard progress == nil else { return }
        let asset = AVURLAsset(url: source), work = Self.workFile("mp4")
        guard let session = AVAssetExportSession(asset: asset, presetName: size.preset), session.supportedFileTypes.contains(.mp4) else { throw Problem.unreadable }
        progress = 0
        defer { progress = nil; try? FileManager.default.removeItem(at: work) }
        session.outputURL = work
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        if let range { session.timeRange = range }
        nonisolated(unsafe) let running = session
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.progress = Double(running.progress) } }
        RunLoop.main.add(timer, forMode: .common)
        await withCheckedContinuation { done in session.exportAsynchronously { done.resume() } }
        timer.invalidate()
        guard session.status == .completed else { throw session.error ?? Problem.unreadable }
        try Self.place(work, at: target)
    }

    func gif(_ source: URL, range: CMTimeRange?, width: Int, framesPerSecond: Double, to target: URL) async throws {
        guard progress == nil else { return }
        progress = 0
        let work = Self.workFile("gif")
        defer { progress = nil; try? FileManager.default.removeItem(at: work) }
        let asset = AVURLAsset(url: source)
        let all = try await asset.load(.duration), start = range?.start.seconds ?? 0, end = range?.end.seconds ?? all.seconds
        guard let plan = GIFPlan(from: start, to: end, framesPerSecond: framesPerSecond) else { throw Problem.tooLong(GIFPlan.longest(framesPerSecond: framesPerSecond)) }
        try await Task.detached(priority: .userInitiated) {
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: width, height: width * 4)
            generator.requestedTimeToleranceBefore = CMTime(seconds: plan.delay, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: plan.delay / 2, preferredTimescale: 600)
            guard let gif = CGImageDestinationCreateWithURL(work as CFURL, UTType.gif.identifier as CFString, plan.times.count, nil) else { throw Problem.unreadable }
            CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            let frame = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: plan.delay, kCGImagePropertyGIFDelayTime: plan.delay]] as CFDictionary
            var done = 0, picture: CGImage?
            for await result in generator.images(for: plan.times.map { CMTime(seconds: $0, preferredTimescale: 600) }) {
                // A picture that cannot be read repeats the one before, so the length stays right.
                picture = (try? result.image) ?? picture
                if let picture { CGImageDestinationAddImage(gif, picture, frame) }
                done += 1
                let part = Double(done) / Double(plan.times.count)
                await MainActor.run { self.progress = part * 0.9 }
            }
            guard picture != nil, CGImageDestinationFinalize(gif) else { throw Problem.unreadable }
        }.value
        try Self.place(work, at: target)
    }

    private static func workFile(_ type: String) -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("navaja-\(UUID().uuidString).\(type)") }

    /// The save panel has asked already before anything is replaced.
    private static func place(_ file: URL, at target: URL) throws {
        if FileManager.default.fileExists(atPath: target.path) { _ = try FileManager.default.replaceItemAt(target, withItemAt: file) } else { try FileManager.default.moveItem(at: file, to: target) }
    }
}
