import AppKit
import ScreenCaptureKit
import SwiftUI

/// Takes one long screenshot of a page while you scroll it. Watches the chosen part of the
/// screen only until you click Done, and keeps the picture in memory until you save it.
@MainActor
final class ScrollingCaptureService: ObservableObject {
    static let shared = ScrollingCaptureService()

    enum State: Equatable { case idle, choosing, running, finishing }

    @Published private(set) var state = State.idle
    @Published fileprivate(set) var height = 0
    @Published fileprivate(set) var isLost = false

    private var chooser: RecordingChooser?
    private var pill: NSPanel?
    private var outline: NSPanel?
    private var stream: SCStream?
    private var receiver: ScrollReceiver?
    private var work: Task<Void, Never>?

    private init() {}

    func toggle() {
        switch state {
        case .idle: begin()
        case .choosing: cancel()
        case .running: finish()
        case .finishing: break
        }
    }

    func begin() {
        guard state == .idle else { return }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            QuickToast.show(String(localized: "Allow Screen Recording for Navaja, then try again"), symbol: "hand.raised")
            return
        }
        state = .choosing
        (height, isLost) = (0, false)
        work = Task {
            await ToolWindow.shared.close("screenshot-annotate")
            guard state == .choosing, !Task.isCancelled else { return }
            let chooser = RecordingChooser(.area, hint: String(localized: "Drag over the part that scrolls. Press Esc to cancel.")) { target in
                let service = ScrollingCaptureService.shared
                service.chooser = nil
                // Whole, even points, so that no pixel is scaled.
                if case .area(let display, let area) = target { service.start(display, CGRect(x: area.minX.rounded(), y: area.minY.rounded(), width: (area.width / 2).rounded(.down) * 2, height: (area.height / 2).rounded(.down) * 2)) } else { service.state = .idle }
            }
            self.chooser = chooser
            chooser.show()
        }
    }

    func cancel() {
        work?.cancel()
        chooser?.close()
        chooser = nil
        let stream = stream
        Task { try? await stream?.stopCapture() }
        tidy()
    }

    func finish() {
        guard state == .running, let receiver else { return }
        state = .finishing
        let stream = stream
        Task {
            try? await stream?.stopCapture()
            let picture = await receiver.finish()
            tidy()
            if let picture { ScreenshotAnnotatorService.shared.use(picture) }
            ToolWindow.shared.open("screenshot-annotate")
        }
    }

    private func start(_ display: CGDirectDisplayID, _ area: CGRect) {
        guard let screen = NSScreen.screens.first(where: { $0.recordingID == display }) else { return tidy() }
        state = .running
        let onScreen = CGRect(x: screen.frame.minX + area.minX, y: screen.frame.maxY - area.maxY, width: area.width, height: area.height)
        outline = ScreenRecordingService.outline(around: onScreen)
        pill = ScreenRecordingService.pill(ScrollingCapturePill(), size: CGSize(width: 330, height: 48), on: screen)
        work = Task {
            do { try await capture(display, area) } catch {
                guard !Task.isCancelled else { return }
                tidy()
                QuickToast.show(error.localizedDescription, symbol: "exclamationmark.triangle", seconds: 4)
            }
        }
    }

    private func capture(_ id: CGDirectDisplayID, _ area: CGRect) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        let own = Set([pill, outline].compactMap { $0.map { CGWindowID($0.windowNumber) } })
        guard let display = content.displays.first(where: { $0.displayID == id }) else { throw RecordingWriter.Problem.nothing }
        let filter = SCContentFilter(display: display, excludingWindows: content.windows.filter { own.contains($0.windowID) }), configuration = SCStreamConfiguration()
        let pixels = RecordingPlan.pixels(area.size, scale: Double(filter.pointPixelScale))
        configuration.sourceRect = area
        configuration.width = pixels.width
        configuration.height = pixels.height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 20)
        configuration.queueDepth = 6
        configuration.showsCursor = false
        configuration.captureResolution = .best
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        let receiver = ScrollReceiver()
        self.receiver = receiver
        let stream = SCStream(filter: filter, configuration: configuration, delegate: receiver)
        try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: receiver.queue)
        self.stream = stream
        try await stream.startCapture()
        if Task.isCancelled {
            try? await stream.stopCapture()
            throw CancellationError()
        }
    }

    private func tidy() {
        [pill, outline].forEach { $0?.close() }
        (pill, outline, stream, receiver) = (nil, nil, nil, nil)
        state = .idle
    }
}

/// Puts the frames together on its own queue.
private final class ScrollReceiver: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "navaja.scrolling-screenshot", qos: .userInitiated)
    private let collector = ScrollCollector()
    private var isFull = false

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !isFull, let pixels = buffer.imageBuffer, let rows = Self.read(pixels, ScrollRows.init) else { return }
        let status = collector.add(rows) { Self.read(pixels, Self.picture) }
        let height = collector.height
        isFull = status == .full
        Task { @MainActor in
            let service = ScrollingCaptureService.shared
            guard service.state == .running else { return }
            (service.height, service.isLost) = (height, status == .lost)
            if status == .full { service.finish() }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) { Task { @MainActor in ScrollingCaptureService.shared.finish() } }

    func finish() async -> CGImage? { await withCheckedContinuation { done in queue.async { done.resume(returning: self.collector.finish()) } } }

    private static func read<T>(_ pixels: CVPixelBuffer, _ use: (UnsafeRawPointer, Int, Int, Int) -> T?) -> T? {
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        return CVPixelBufferGetBaseAddress(pixels).flatMap { use($0, CVPixelBufferGetWidth(pixels), CVPixelBufferGetHeight(pixels), CVPixelBufferGetBytesPerRow(pixels)) }
    }

    /// A copy, because the buffer is used again for later frames.
    private static func picture(_ bytes: UnsafeRawPointer, _ width: Int, _ height: Int, _ bytesPerRow: Int) -> CGImage? {
        guard let data = CFDataCreate(nil, bytes.assumingMemoryBound(to: UInt8.self), bytesPerRow * height), let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

struct ScrollingCapturePill: View {
    @ObservedObject private var service = ScrollingCaptureService.shared

    var body: some View {
        HStack(spacing: 10) {
            if service.state == .finishing {
                ProgressView().controlSize(.small)
                Text("Putting it together…")
                Spacer(minLength: 0)
            } else {
                if service.isLost {
                    Label("Too fast. Scroll back a little.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                } else {
                    Label("Scroll down slowly", systemImage: "arrow.down")
                    if service.height > 0 { Text(verbatim: "\(service.height) px").foregroundStyle(.secondary).monospacedDigit() }
                }
                Spacer(minLength: 0)
                Button("Done") { service.finish() }.buttonStyle(.borderedProminent)
                Button { service.cancel() } label: { Image(systemName: "xmark") }.accessibilityLabel("Cancel")
            }
        }
        .lineLimit(1).font(.system(size: 12)).padding(.horizontal, 14).frame(width: 330, height: 44).background(.regularMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(.primary.opacity(0.12)) }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
