import AppKit

/// Dims every screen while you drag over an area, or click a window or a display. Escape cancels.
@MainActor
final class RecordingChooser {
    private let source: RecordingOptions.Source
    private let done: (ScreenRecordingService.Target?) -> Void
    private let hint: String?
    private var panels: [NSPanel] = []

    init(_ source: RecordingOptions.Source, hint: String? = nil, done: @escaping (ScreenRecordingService.Target?) -> Void) {
        self.source = source
        self.hint = hint
        self.done = done
    }

    func show() {
        let windows = source == .window ? Self.windows() : []
        for screen in NSScreen.screens {
            let panel = ChooserPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .screenSaver
            panel.isReleasedWhenClosed = false
            panel.acceptsMouseMovedEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.onCancel = { [weak self] in self?.finish(nil) }
            panel.contentView = ChooserView(source, hint: hint, screen: screen, windows: windows) { [weak self] in self?.finish($0) }
            panels.append(panel)
        }
        let pointer = NSEvent.mouseLocation
        panels.forEach { $0.orderFrontRegardless() }
        (panels.first { NSMouseInRect(pointer, $0.frame, false) } ?? panels.first)?.makeKey()
    }

    func close() {
        panels.forEach { $0.close() }
        panels = []
    }

    private func finish(_ target: ScreenRecordingService.Target?) {
        guard !panels.isEmpty else { return }
        close()
        done(target)
    }

    /// Front to back, in AppKit's coordinates.
    private static func windows() -> [(id: CGWindowID, frame: CGRect)] {
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return all.compactMap { info in
            guard info[kCGWindowLayer] as? Int == 0, info[kCGWindowAlpha] as? Double ?? 1 > 0, info[kCGWindowOwnerPID] as? Int32 != getpid(),
                  let id = info[kCGWindowNumber] as? CGWindowID, let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 60, frame.height > 60 else { return nil }
            return (id, CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height))
        }
    }
}

private final class ChooserPanel: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { onCancel() } }
}

private final class ChooserView: NSView {
    private let source: RecordingOptions.Source
    private let hint: String?
    private let screen: NSScreen
    private let windows: [(id: CGWindowID, frame: CGRect)]
    private let choose: (ScreenRecordingService.Target) -> Void
    private var start: CGPoint?
    /// What is lit, in this view.
    private var lit: CGRect? { didSet { if lit != oldValue { needsDisplay = true } } }

    init(_ source: RecordingOptions.Source, hint: String?, screen: NSScreen, windows: [(id: CGWindowID, frame: CGRect)], choose: @escaping (ScreenRecordingService.Target) -> Void) {
        self.source = source
        self.hint = hint
        self.screen = screen
        self.windows = windows
        self.choose = choose
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { (source == .area ? NSCursor.crosshair : .pointingHand).set() }
    override func mouseEntered(with event: NSEvent) { window?.makeKey(); point(event) }
    override func mouseExited(with event: NSEvent) { if start == nil { lit = nil } }
    override func mouseMoved(with event: NSEvent) { point(event) }

    private func window(at event: NSEvent) -> (id: CGWindowID, frame: CGRect)? {
        let point = CGPoint(x: event.locationInWindow.x + screen.frame.minX, y: event.locationInWindow.y + screen.frame.minY)
        return windows.first { $0.frame.contains(point) }
    }

    private func point(_ event: NSEvent) {
        switch source {
        case .area: break
        case .window: lit = window(at: event)?.frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        case .display: lit = bounds
        }
    }

    override func mouseDown(with event: NSEvent) { if source == .area { start = event.locationInWindow } }

    override func mouseDragged(with event: NSEvent) {
        if let start { lit = RecordingPlan.between(start, event.locationInWindow).intersection(bounds) }
    }

    override func mouseUp(with event: NSEvent) {
        guard let id = screen.recordingID else { return }
        switch source {
        case .area:
            let area = lit
            (start, lit) = (nil, nil)
            // A click or a slip of the hand is not an area.
            guard let area, area.width >= 24, area.height >= 24 else { return }
            choose(.area(id, RecordingPlan.onDisplay(area.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY), screen: screen.frame)))
        case .window: if let found = window(at: event) { choose(.window(found.id)) }
        case .display: choose(.display(id))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()
        if let lit {
            // Not quite clear: a click would go through to what is below.
            NSColor.black.withAlphaComponent(0.01).setFill()
            lit.fill(using: .copy)
            NSColor.controlAccentColor.setStroke()
            let border = NSBezierPath(rect: lit.insetBy(dx: 1, dy: 1))
            border.lineWidth = 2
            border.stroke()
            if source == .area { label("\(Int(lit.width)) × \(Int(lit.height))", at: CGPoint(x: lit.midX, y: max(lit.minY - 28, 8))) }
        }
        guard start == nil else { return }
        let standard = switch source {
        case .area: String(localized: "Drag over the part to record. Press Esc to cancel.")
        case .window: String(localized: "Click the window to record. Press Esc to cancel.")
        case .display: String(localized: "Click the display to record. Press Esc to cancel.")
        }
        label(hint ?? standard, at: CGPoint(x: bounds.midX, y: bounds.maxY - 90))
    }

    private func label(_ text: String, at point: CGPoint) {
        let text = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white]), size = text.size()
        let box = CGRect(x: point.x - size.width / 2 - 12, y: point.y - 4, width: size.width + 24, height: size.height + 8)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2).fill()
        text.draw(at: CGPoint(x: box.minX + 12, y: box.minY + 4))
    }
}
