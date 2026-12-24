import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI

/// Records a part of the screen, a window or a display into a video on this Mac.
/// Does nothing until you press Record, and nothing is sent anywhere.
@MainActor
final class ScreenRecordingService: ObservableObject {
    static let shared = ScreenRecordingService()
    private static let key = "navaja.recording"

    enum State: Equatable { case idle, choosing, starting(Int), recording(Date), saving }
    enum Target { case area(CGDirectDisplayID, CGRect), window(CGWindowID), display(CGDirectDisplayID) }

    @Published var options: RecordingOptions { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(options), forKey: Self.key) } }
    @Published private(set) var state = State.idle
    /// The last recording, or a video that was opened.
    @Published var clip: URL?
    @Published private(set) var message: String?

    private var chooser: RecordingChooser?
    private var pill: NSPanel?
    private var outline: NSPanel?
    private var stream: SCStream?
    private var receiver: RecordingReceiver?
    private var writer: RecordingWriter?
    private var starting: Task<Void, Never>?
    private var awake: NSObjectProtocol?
    private var hadRings = false, hadKeys = false

    private init() {
        options = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(RecordingOptions.self, from: $0) }?.checked ?? RecordingOptions()
    }

    var isRecording: Bool { if case .recording = state { true } else { false } }

    /// The shortcut: starts, or stops what runs.
    func toggle() {
        switch state {
        case .idle: begin()
        case .choosing, .starting: cancel()
        case .recording: stop()
        case .saving: break
        }
    }

    func begin() {
        guard state == .idle else { return }
        message = nil
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            QuickToast.show(String(localized: "Allow Screen Recording for Navaja, then try again"), symbol: "hand.raised")
            return
        }
        state = .choosing
        starting = Task {
            if options.hasMicrophone, !(await AVCaptureDevice.requestAccess(for: .audio)) {
                options.hasMicrophone = false
                QuickToast.show(String(localized: "Navaja may not use the microphone, so it records without it"), symbol: "mic.slash", seconds: 4)
            }
            // Out of the way, so that what is behind it can be chosen.
            await ToolWindow.shared.close("screen-recording")
            guard state == .choosing, !Task.isCancelled else { return }
            if options.source == .display, NSScreen.screens.count == 1, let id = NSScreen.screens[0].recordingID { return start(.display(id)) }
            let chooser = RecordingChooser(options.source) { target in
                let service = ScreenRecordingService.shared
                service.chooser = nil
                if let target { service.start(target) } else { service.state = .idle }
            }
            self.chooser = chooser
            chooser.show()
        }
    }

    func cancel() {
        starting?.cancel()
        chooser?.close()
        chooser = nil
        tidy()
        state = .idle
    }

    private func start(_ target: Target) {
        state = .starting(options.countsDown ? 3 : 0)
        showPill(target)
        starting = Task {
            do {
                for left in stride(from: options.countsDown ? 3 : 0, to: 0, by: -1) {
                    state = .starting(left)
                    try await Task.sleep(for: .seconds(1))
                }
                state = .starting(0)
                try await capture(target)
            } catch {
                guard !Task.isCancelled else { return }
                await fail(error)
            }
        }
    }

    // MARK: Capture

    private func capture(_ target: Target) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        // The Stop button and the outline are not in the picture.
        let own = Set([pill, outline].compactMap { $0.map { CGWindowID($0.windowNumber) } }), hidden = content.windows.filter { own.contains($0.windowID) }
        let filter: SCContentFilter, configuration = SCStreamConfiguration()
        var size: CGSize
        switch target {
        case .window(let id):
            guard let window = content.windows.first(where: { $0.windowID == id }) else { throw RecordingWriter.Problem.nothing }
            filter = SCContentFilter(desktopIndependentWindow: window)
            configuration.ignoreShadowsSingleWindow = true
            size = window.frame.size
        case .area(let id, _), .display(let id):
            guard let display = content.displays.first(where: { $0.displayID == id }) else { throw RecordingWriter.Problem.nothing }
            filter = SCContentFilter(display: display, excludingWindows: hidden)
            size = display.frame.size
            if case .area(_, let rect) = target {
                configuration.sourceRect = rect
                size = rect.size
            }
        }
        let pixels = RecordingPlan.pixels(size, scale: Double(filter.pointPixelScale))
        configuration.width = pixels.width
        configuration.height = pixels.height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.framesPerSecond))
        configuration.queueDepth = 8
        configuration.showsCursor = options.showsPointer
        configuration.captureResolution = .best
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        var tracks: [RecordingWriter.Track] = []
        if options.hasSound {
            configuration.capturesAudio = true
            configuration.sampleRate = 48_000
            configuration.channelCount = 2
            configuration.excludesCurrentProcessAudio = true
            tracks.append(.sound)
        }
        if options.hasMicrophone, #available(macOS 15.0, *) {
            configuration.captureMicrophone = true
            tracks.append(.microphone)
        }
        let writer = try RecordingWriter(url: Self.newFile(), pixels: pixels, framesPerSecond: options.framesPerSecond, tracks: tracks)
        self.writer = writer
        let receiver = RecordingReceiver(writer) { [weak self] in self?.stop() }
        self.receiver = receiver
        let stream = SCStream(filter: filter, configuration: configuration, delegate: receiver)
        try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: writer.queue)
        if options.hasSound { try stream.addStreamOutput(receiver, type: .audio, sampleHandlerQueue: writer.queue) }
        if tracks.contains(.microphone), #available(macOS 15.0, *) { try stream.addStreamOutput(receiver, type: .microphone, sampleHandlerQueue: writer.queue) }
        self.stream = stream
        do {
            try await stream.startCapture()
            try Task.checkCancellation()
        } catch {
            if Task.isCancelled {
                try? await stream.stopCapture()
                try? await writer.finish()
                try? FileManager.default.removeItem(at: writer.url)
            }
            throw error
        }
        // Rings and keys are windows of their own, so a recording of one window has none.
        (hadRings, hadKeys) = (ClickRingsService.shared.isEnabled, KeystrokeVisualizerService.shared.isEnabled)
        if options.source != .window {
            if options.showsClicks { ClickRingsService.shared.isEnabled = true }
            if options.showsKeys { KeystrokeVisualizerService.shared.isEnabled = true }
        }
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: String(localized: "Recording the screen"))
        state = .recording(Date())
    }

    func stop() { end(keeps: true) }
    func discard() { end(keeps: false) }

    private func end(keeps: Bool) {
        guard isRecording, let writer else { return }
        state = .saving
        let stream = stream
        Task {
            try? await stream?.stopCapture()
            var problem: (any Error)?
            do { try await writer.finish() } catch { problem = error }
            tidy()
            state = .idle
            if let problem {
                try? FileManager.default.removeItem(at: writer.url)
                message = problem.localizedDescription
            } else if keeps {
                clip = writer.url
            } else {
                try? FileManager.default.trashItem(at: writer.url, resultingItemURL: nil)
                return QuickToast.show(String(localized: "Recording moved to the Trash"), symbol: "trash")
            }
            ToolWindow.shared.open("screen-recording")
        }
    }

    private func fail(_ error: any Error) async {
        try? await stream?.stopCapture()
        if let writer {
            try? await writer.finish()
            try? FileManager.default.removeItem(at: writer.url)
        }
        tidy()
        state = .idle
        message = error.localizedDescription
        ToolWindow.shared.open("screen-recording")
    }

    private func tidy() {
        if isRecording || state == .saving {
            if !hadRings { ClickRingsService.shared.isEnabled = false }
            if !hadKeys { KeystrokeVisualizerService.shared.isEnabled = false }
        }
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        [pill, outline].forEach { $0?.close() }
        (pill, outline, stream, receiver, writer, awake) = (nil, nil, nil, nil, nil, nil)
    }

    /// Keeps what was recorded so far when Navaja quits.
    func finishOnQuit() { if isRecording { writer?.finishNow() } }

    private static func newFile() throws -> URL {
        let folder = try FileManager.default.url(for: .moviesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return folder.appendingPathComponent(RecordingPlan.fileName(Date()))
    }

    // MARK: Windows

    private func showPill(_ target: Target) {
        let screen: NSScreen?, area: CGRect?
        switch target {
        case .area(let id, let rect):
            screen = NSScreen.screens.first { $0.recordingID == id }
            area = screen.map { CGRect(x: $0.frame.minX + rect.minX, y: $0.frame.maxY - rect.maxY, width: rect.width, height: rect.height) }
        case .display(let id): (screen, area) = (NSScreen.screens.first { $0.recordingID == id }, nil)
        case .window: (screen, area) = (NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }, nil)
        }
        guard let screen = screen ?? NSScreen.main else { return }
        outline = area.map(Self.outline)
        pill = Self.pill(RecordingPill(), size: CGSize(width: 220, height: 48), on: screen)
    }

    static func outline(around area: CGRect) -> NSPanel {
        let window = panel(area.insetBy(dx: -3, dy: -3))
        window.ignoresMouseEvents = true
        window.contentView = NSHostingView(rootView: Rectangle().strokeBorder(.red, lineWidth: 2))
        window.orderFrontRegardless()
        return window
    }

    static func pill(_ view: some View, size: CGSize, on screen: NSScreen) -> NSPanel {
        let visible = screen.visibleFrame
        let window = panel(CGRect(x: visible.midX - size.width / 2, y: visible.minY + 24, width: size.width, height: size.height))
        window.isMovableByWindowBackground = true
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        return window
    }

    private static func panel(_ frame: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }
}

extension NSScreen {
    var recordingID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}

/// Hands pictures and sound to the file, on the writer's queue.
private final class RecordingReceiver: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let writer: RecordingWriter
    private let onStop: @MainActor @Sendable () -> Void

    init(_ writer: RecordingWriter, onStop: @escaping @MainActor @Sendable () -> Void) {
        self.writer = writer
        self.onStop = onStop
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard buffer.isValid else { return }
        switch type {
        case .screen: if buffer.imageBuffer != nil { writer.add(picture: buffer) }
        case .audio: writer.add(sound: buffer, to: .sound)
        default: writer.add(sound: buffer, to: .microphone)
        }
    }

    /// The display or window went away, or it was stopped from the menu bar. What there is gets saved.
    func stream(_ stream: SCStream, didStopWithError error: any Error) { Task { @MainActor in onStop() } }
}

/// The time and a Stop button, on top of everything but not in the recording.
struct RecordingPill: View {
    @ObservedObject private var service = ScreenRecordingService.shared

    var body: some View {
        HStack(spacing: 10) {
            switch service.state {
            case .recording(let since):
                Circle().fill(.red).frame(width: 10, height: 10)
                TimelineView(.periodic(from: since, by: 1)) { Text(verbatim: NowPlaying.clock($0.date.timeIntervalSince(since))).monospacedDigit() }
                Spacer(minLength: 0)
                Button("Stop") { service.stop() }.buttonStyle(.borderedProminent).tint(.red)
                Button { service.discard() } label: { Image(systemName: "trash") }.help("Stop and move the recording to the Trash").accessibilityLabel("Discard")
            case .starting(let left):
                Text(left > 0 ? "Recording in \(left)" : "Starting…").monospacedDigit()
                Spacer(minLength: 0)
                Button("Cancel") { service.cancel() }
            default:
                ProgressView().controlSize(.small)
                Text("Saving…")
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14).frame(width: 220, height: 44).background(.regularMaterial, in: Capsule())
        .overlay { Capsule().strokeBorder(.primary.opacity(0.12)) }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
