import AppKit
import AVFoundation
import os.log
import ScreenCaptureKit

/// Shows a display live in a small window that stays on top, such as a virtual display or one
/// across the room. Captures only while such a window can be seen; nothing is stored or sent.
@MainActor
final class PictureInPictureService: ObservableObject {
    static let shared = PictureInPictureService()

    @Published private(set) var shown: Set<CGDirectDisplayID> = []
    private var windows: [CGDirectDisplayID: PictureInPictureWindow] = [:]

    private init() {}

    func toggle(_ display: DisplayInfo) {
        let id = display.displayID
        if let window = windows[id] { return window.close() }
        // Asks the first time only; afterwards macOS sends people to System Settings itself.
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else { return }
        let window = PictureInPictureWindow(display: id, name: display.name, size: CGDisplayBounds(id).size) { [weak self] in
            self?.windows[id] = nil
            self?.shown.remove(id)
        }
        windows[id] = window
        shown.insert(id)
        window.orderFrontRegardless()
        window.refreshCapture()
    }
}

/// Hands the frames to the layer, on the stream's own queue.
private final class FrameReceiver: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let layer = AVSampleBufferDisplayLayer()
    private let onStop: @MainActor @Sendable () -> Void

    @MainActor init(onStop: @escaping @MainActor @Sendable () -> Void) {
        self.onStop = onStop
        layer.videoGravity = .resizeAspect
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        // A frame without a picture says only that nothing changed.
        guard type == .screen, buffer.isValid, buffer.imageBuffer != nil else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true), CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(buffer)
    }

    /// The display went away, or capturing was ended from the menu bar.
    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor in onStop() }
    }
}

private final class PictureInPictureWindow: NSPanel, NSWindowDelegate {
    private let display: CGDirectDisplayID
    private let onClose: () -> Void
    private var receiver: FrameReceiver?
    private var stream: SCStream?
    private var work: Task<Void, Never>?

    init(display: CGDirectDisplayID, name: String, size: CGSize, onClose: @escaping () -> Void) {
        self.display = display
        self.onClose = onClose
        let shape = CGSize(width: max(1, size.width), height: max(1, size.height))
        let width = shape.width >= shape.height ? 420 : 420 * shape.width / shape.height
        super.init(contentRect: CGRect(x: 0, y: 0, width: width, height: width * shape.height / shape.width),
                   styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = name
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        level = .floating
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .black
        contentAspectRatio = shape
        contentMinSize = CGSize(width: 160, height: 160 * shape.height / shape.width)
        delegate = self
        let receiver = FrameReceiver { [weak self] in self?.close() }
        self.receiver = receiver
        let view = NSView()
        view.layer = receiver.layer
        view.wantsLayer = true
        view.setAccessibilityLabel(name)
        contentView = view
        // On a screen other than the one it shows, where there is one.
        let screens = NSScreen.screens
        if let screen = screens.first(where: { $0 != NSScreen.screen(for: display) }) ?? screens.first {
            setFrameOrigin(CGPoint(x: screen.visibleFrame.maxX - frame.width - 20, y: screen.visibleFrame.minY + 20))
        }
    }

    /// Captures at the window's size while it can be seen, and not at all otherwise.
    func refreshCapture() {
        let wanted = isVisible && occlusionState.contains(.visible), previous = work
        work = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            do {
                if !wanted {
                    let old = stream
                    stream = nil
                    try await old?.stopCapture()
                } else if let stream {
                    try await stream.updateConfiguration(configuration())
                } else {
                    try await begin()
                }
            } catch {
                Logger(subsystem: "com.crisp.app", category: "pip").error("Capture failed: \(error.localizedDescription, privacy: .public)")
                if wanted { close() }
            }
        }
    }

    private func begin() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard isVisible, let receiver, let source = content.displays.first(where: { $0.displayID == display }) else { return close() }
        // Without this app's windows, or a window on the display it shows would show itself.
        let own = content.applications.filter { $0.processID == getpid() }
        let stream = SCStream(filter: SCContentFilter(display: source, excludingApplications: own, exceptingWindows: []),
                              configuration: configuration(), delegate: receiver)
        try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: DispatchQueue(label: "crisp.pip"))
        try await stream.startCapture()
        self.stream = stream
    }

    private func configuration() -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration(), size = contentView?.bounds.size ?? frame.size
        configuration.width = max(2, Int(size.width * backingScaleFactor))
        configuration.height = max(2, Int(size.height * backingScaleFactor))
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.queueDepth = 4
        configuration.showsCursor = true
        return configuration
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { refreshCapture() }
    func windowDidEndLiveResize(_ notification: Notification) { refreshCapture() }
    func windowDidChangeBackingProperties(_ notification: Notification) { refreshCapture() }

    func windowWillClose(_ notification: Notification) {
        let old = stream, previous = work
        stream = nil
        work = nil
        Task {
            await previous?.value
            try? await old?.stopCapture()
            // One that was still starting as the window closed.
            let late = self.stream
            self.stream = nil
            try? await late?.stopCapture()
            self.receiver = nil
        }
        onClose()
    }
}
