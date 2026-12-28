import AppKit
import ApplicationServices
import AVFoundation
import os.log
import ScreenCaptureKit

/// Pins any third-party window on top using public Apple APIs only:
/// - Live Floating Preview mode: ScreenCaptureKit desktop-independent window capture in a floating NSPanel
///   with opacity, accent border, click-through, and double-click to focus the source window.
/// - Focus Raise fallback: brings pinned windows forward via Accessibility without Screen Recording.
@MainActor
final class AlwaysOnTopService: ObservableObject {
    static let shared = AlwaysOnTopService()

    private enum Keys {
        static let config = "navaja.alwaysOnTop.config"
    }

    @Published var config: AlwaysOnTopConfig {
        didSet {
            config.opacity = AlwaysOnTopCore.clampedOpacity(config.opacity)
            config.fps = AlwaysOnTopCore.clampedFPS(config.fps)
            if let data = try? JSONEncoder().encode(config) {
                UserDefaults.standard.set(data, forKey: Keys.config)
            }
            if config.mode != oldValue.mode {
                syncPanelsForModeChange()
            } else {
                applyStyleToPanels()
            }
        }
    }

    @Published private(set) var candidates: [PinnedWindowTarget] = []
    @Published private(set) var pinned: [PinnedWindowTarget] = []
    @Published private(set) var statusMessage: String?

    private var panels: [CGWindowID: PinnedWindowPanel] = [:]

    private init() {
        if let data = UserDefaults.standard.data(forKey: Keys.config),
           let decoded = try? JSONDecoder().decode(AlwaysOnTopConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = AlwaysOnTopConfig()
        }
    }

    var isActive: Bool { !pinned.isEmpty }

    func refreshCandidates() {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var raw: [PinnedWindowTarget] = []
        raw.reserveCapacity(info.count)

        for entry in info {
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0,
                  let windowNumber = entry[kCGWindowNumber as String] as? UInt32,
                  let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let ownerName = entry[kCGWindowOwnerName as String] as? String,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            let title = entry[kCGWindowName as String] as? String ?? ""
            raw.append(PinnedWindowTarget(
                windowID: CGWindowID(windowNumber),
                ownerPID: ownerPID,
                appName: ownerName,
                title: title,
                bounds: bounds
            ))
        }
        candidates = AlwaysOnTopCore.filterCandidates(raw, ownPID: getpid())
    }

    func togglePin(_ target: PinnedWindowTarget) {
        if isPinned(target.windowID) {
            unpin(target.windowID)
        } else {
            pin(target)
        }
    }

    func isPinned(_ windowID: CGWindowID) -> Bool {
        pinned.contains(where: { $0.windowID == windowID })
    }

    func pin(_ target: PinnedWindowTarget) {
        statusMessage = nil
        guard !isPinned(target.windowID) else { return }

        switch config.mode {
        case .livePIP:
            guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
                statusMessage = "Grant Screen Recording in System Settings for Live Floating Preview, or switch to Focus Raise mode."
                return
            }
            let screen = NSScreen.main?.visibleFrame ?? NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            let frame = AlwaysOnTopCore.panelFrame(for: target.bounds.size, visibleScreen: screen, existingCount: panels.count)
            let panel = PinnedWindowPanel(
                target: target,
                initialFrame: frame,
                config: config,
                onFocusSource: { [weak self] in self?.focusSourceWindow(target) },
                onClose: { [weak self] in
                    self?.panels.removeValue(forKey: target.windowID)
                    self?.pinned.removeAll { $0.windowID == target.windowID }
                }
            )
            panels[target.windowID] = panel
            pinned.append(target)
            panel.orderFrontRegardless()
            panel.refreshCapture()
            statusMessage = "Pinned \(target.displayLabel) on top."

        case .focusRaise:
            pinned.append(target)
            focusSourceWindow(target)
            statusMessage = "Pinned \(target.displayLabel) in Focus Raise mode."
        }
    }

    func unpin(_ windowID: CGWindowID) {
        if let panel = panels.removeValue(forKey: windowID) {
            panel.close()
        }
        pinned.removeAll { $0.windowID == windowID }
    }

    func unpinAll() {
        let allPanels = Array(panels.values)
        panels.removeAll()
        pinned.removeAll()
        allPanels.forEach { $0.close() }
    }

    func raiseAllPinned() {
        for target in pinned {
            focusSourceWindow(target)
        }
    }

    func focusSourceWindow(_ target: PinnedWindowTarget) {
        if let app = NSRunningApplication(processIdentifier: target.ownerPID) {
            app.activate(options: [.activateAllWindows])
        }
        guard AXIsProcessTrusted() else {
            statusMessage = "Activated \(target.appName). Grant Accessibility in System Settings to raise specific windows."
            return
        }
        let appElement = AXUIElementCreateApplication(target.ownerPID)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement], !axWindows.isEmpty else {
            return
        }
        let descriptors: [(title: String, bounds: CGRect?)] = axWindows.map { axWin in
            var titleRef: CFTypeRef?
            let title = (AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef) == .success) ? (titleRef as? String ?? "") : ""
            let bounds = axWindowBounds(axWin)
            return (title: title, bounds: bounds)
        }
        if let matchIndex = AlwaysOnTopCore.bestMatchingWindowIndex(
            targetTitle: target.title,
            targetBounds: target.bounds,
            candidates: descriptors
        ) {
            AXUIElementPerformAction(axWindows[matchIndex], kAXRaiseAction as CFString)
        }
    }

    private func axWindowBounds(_ axWin: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axWin, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(axWin, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }

    private func syncPanelsForModeChange() {
        switch config.mode {
        case .focusRaise:
            let openPanels = Array(panels.values)
            panels.removeAll()
            openPanels.forEach { $0.closeWithoutCallback() }
            if !pinned.isEmpty {
                statusMessage = "Switched \(pinned.count) pinned \(pinned.count == 1 ? "window" : "windows") to Focus Raise mode."
            }
        case .livePIP:
            guard !pinned.isEmpty else { return }
            guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
                statusMessage = "Grant Screen Recording in System Settings to show live floating previews."
                return
            }
            let screen = NSScreen.main?.visibleFrame ?? NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            for target in pinned where panels[target.windowID] == nil {
                let frame = AlwaysOnTopCore.panelFrame(for: target.bounds.size, visibleScreen: screen, existingCount: panels.count)
                let panel = PinnedWindowPanel(
                    target: target,
                    initialFrame: frame,
                    config: config,
                    onFocusSource: { [weak self] in self?.focusSourceWindow(target) },
                    onClose: { [weak self] in
                        self?.panels.removeValue(forKey: target.windowID)
                        self?.pinned.removeAll { $0.windowID == target.windowID }
                    }
                )
                panels[target.windowID] = panel
                panel.orderFrontRegardless()
                panel.refreshCapture()
            }
            statusMessage = "Opened live floating previews for \(pinned.count) pinned \(pinned.count == 1 ? "window" : "windows")."
        }
    }

    private func applyStyleToPanels() {
        for panel in panels.values {
            panel.apply(config: config)
        }
    }
}

// MARK: - ScreenCaptureKit Frame Receiver

private final class WindowFrameReceiver: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let layer = AVSampleBufferDisplayLayer()
    private let onStop: @MainActor @Sendable () -> Void

    @MainActor init(onStop: @escaping @MainActor @Sendable () -> Void) {
        self.onStop = onStop
        layer.videoGravity = .resizeAspect
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid, buffer.imageBuffer != nil else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true), CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                first,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(buffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor in onStop() }
    }
}

// MARK: - Floating Preview Panel

private final class PinnedWindowContentView: NSView {
    var onDoubleClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
        } else {
            super.mouseDown(with: event)
        }
    }
}

private final class PinnedWindowPanel: NSPanel, NSWindowDelegate {
    private let target: PinnedWindowTarget
    private let onClose: () -> Void
    private var suppressCloseCallback = false
    private var receiver: WindowFrameReceiver?
    private var stream: SCStream?
    private var work: Task<Void, Never>?
    private var fps: Int

    init(
        target: PinnedWindowTarget,
        initialFrame: CGRect,
        config: AlwaysOnTopConfig,
        onFocusSource: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.target = target
        self.onClose = onClose
        self.fps = config.fps
        super.init(
            contentRect: initialFrame,
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isReleasedWhenClosed = false
        title = target.displayLabel
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        level = .floating
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        backgroundColor = .black
        let aspect = CGSize(width: max(1, target.bounds.width), height: max(1, target.bounds.height))
        contentAspectRatio = aspect
        contentMinSize = CGSize(width: 160, height: max(100, 160 * aspect.height / aspect.width))
        delegate = self

        let receiver = WindowFrameReceiver { [weak self] in self?.close() }
        self.receiver = receiver
        let view = PinnedWindowContentView(frame: CGRect(origin: .zero, size: initialFrame.size))
        view.layer = receiver.layer
        view.wantsLayer = true
        view.onDoubleClick = onFocusSource
        view.setAccessibilityLabel(target.displayLabel)
        contentView = view

        apply(config: config)
    }

    func apply(config: AlwaysOnTopConfig) {
        alphaValue = CGFloat(AlwaysOnTopCore.clampedOpacity(config.opacity))
        ignoresMouseEvents = config.clickThrough
        collectionBehavior = config.showOnAllSpaces ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.managed]
        if let layer = contentView?.layer {
            layer.borderWidth = config.showBorder ? 2.5 : 0
            layer.borderColor = config.showBorder ? NSColor.controlAccentColor.cgColor : nil
            layer.cornerRadius = 8
            layer.masksToBounds = true
        }
        let nextFPS = AlwaysOnTopCore.clampedFPS(config.fps)
        if nextFPS != fps {
            fps = nextFPS
            refreshCapture()
        }
    }

    func refreshCapture() {
        let wanted = isVisible && occlusionState.contains(.visible)
        let previous = work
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
                Logger(subsystem: "com.crisp.app", category: "always-on-top").error("Window capture failed: \(error.localizedDescription, privacy: .public)")
                if wanted { close() }
            }
        }
    }

    private func begin() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard isVisible, let receiver, let scWindow = content.windows.first(where: { $0.windowID == target.windowID }) else {
            return close()
        }
        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let stream = SCStream(filter: filter, configuration: configuration(), delegate: receiver)
        try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: DispatchQueue(label: "ca.navaja.alwaysontop.\(target.windowID)"))
        try await stream.startCapture()
        self.stream = stream
    }

    private func configuration() -> SCStreamConfiguration {
        let cfg = SCStreamConfiguration()
        let size = contentView?.bounds.size ?? frame.size
        cfg.width = max(2, Int(size.width * backingScaleFactor))
        cfg.height = max(2, Int(size.height * backingScaleFactor))
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(10, fps)))
        cfg.queueDepth = 4
        cfg.showsCursor = false
        return cfg
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { refreshCapture() }
    func windowDidEndLiveResize(_ notification: Notification) { refreshCapture() }
    func windowDidChangeBackingProperties(_ notification: Notification) { refreshCapture() }

    func closeWithoutCallback() {
        suppressCloseCallback = true
        close()
    }

    func windowWillClose(_ notification: Notification) {
        let old = stream
        let previous = work
        stream = nil
        work = nil
        Task {
            await previous?.value
            try? await old?.stopCapture()
            let late = self.stream
            self.stream = nil
            try? await late?.stopCapture()
            self.receiver = nil
        }
        if !suppressCloseCallback {
            onClose()
        }
    }
}
