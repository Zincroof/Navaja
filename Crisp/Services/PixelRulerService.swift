import AppKit

/// On-demand screen pixel ruler overlay.
/// Zero background cost, zero timers, and zero Screen Recording permission required.
@MainActor
final class PixelRulerService: ObservableObject {
    static let shared = PixelRulerService()

    @Published private(set) var isActive = false
    @Published private(set) var lastMeasurement: String?

    private var window: RulerOverlayWindow?

    private init() {}

    func toggle() {
        if isActive {
            close()
        } else {
            open()
        }
    }

    func open() {
        guard !isActive else { return }
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }

        let overlay = RulerOverlayWindow(screen: screen) { [weak self] text in
            guard let self else { return }
            self.lastMeasurement = text
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
        } onDismiss: { [weak self] in
            self?.close()
        }

        window = overlay
        isActive = true
        NSApp.activate(ignoringOtherApps: true)
        overlay.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard isActive else { return }
        window?.orderOut(nil)
        window = nil
        isActive = false
    }
}

private final class RulerOverlayWindow: NSWindow {
    private let onDismiss: () -> Void

    init(screen: NSScreen, onMeasure: @escaping (String) -> Void, onDismiss: @escaping () -> Void) {
        self.onDismiss = onDismiss
        super.init(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let view = RulerCanvasView(frame: NSRect(origin: .zero, size: screen.frame.size), backingScale: screen.backingScaleFactor, onMeasure: onMeasure, onDismiss: onDismiss)
        contentView = view
        makeFirstResponder(view)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onDismiss()
    }
}

private final class RulerCanvasView: NSView {
    private let backingScale: CGFloat
    private let onMeasure: (String) -> Void
    private let onDismiss: () -> Void

    private var startPoint: NSPoint?
    private var currentPoint: NSPoint?
    private var isDragging = false

    init(frame: NSRect, backingScale: CGFloat, onMeasure: @escaping (String) -> Void, onDismiss: @escaping () -> Void) {
        self.backingScale = backingScale
        self.onMeasure = onMeasure
        self.onDismiss = onDismiss
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onDismiss()
        } else {
            super.keyDown(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onDismiss()
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        startPoint = p
        currentPoint = p
        isDragging = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragging, let start = startPoint else { return }
        let end = convert(event.locationInWindow, from: nil)
        currentPoint = end
        isDragging = false
        let width = Int(abs(end.x - start.x).rounded())
        let height = Int(abs(end.y - start.y).rounded())
        if width > 0 || height > 0 {
            onMeasure("\(width)×\(height)")
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.14).setFill()
        bounds.fill()

        guard let start = startPoint, let end = currentPoint else {
            drawHint(String(localized: "Drag to measure · Esc or right-click to close"))
            return
        }

        let rect = NSRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )

        NSColor.systemBlue.withAlphaComponent(0.18).setFill()
        rect.fill()

        NSColor.systemBlue.setStroke()
        let border = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1.5
        border.stroke()

        let w = Int(rect.width.rounded())
        let h = Int(rect.height.rounded())
        let diag = Int(hypot(rect.width, rect.height).rounded())
        var label = "\(w) × \(h) pt  (diag \(diag))"
        if backingScale > 1.0 {
            let pxW = Int((rect.width * backingScale).rounded())
            let pxH = Int((rect.height * backingScale).rounded())
            label += "  ·  \(pxW) × \(pxH) px"
        }
        if !isDragging && (w > 0 || h > 0) {
            label += "  ·  Copied"
        }
        drawLabel(label, near: rect)
    }

    private func drawHint(_ text: String) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let padX: CGFloat = 14
        let padY: CGFloat = 8
        let box = NSRect(
            x: (bounds.width - size.width) / 2 - padX,
            y: bounds.height - 64,
            width: size.width + padX * 2,
            height: size.height + padY * 2
        )
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9).fill()
        (text as NSString).draw(at: NSPoint(x: box.minX + padX, y: box.minY + padY), withAttributes: attrs)
    }

    private func drawLabel(_ text: String, near rect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let padX: CGFloat = 10
        let padY: CGFloat = 5
        let boxW = size.width + padX * 2
        let boxH = size.height + padY * 2
        var originX = rect.midX - boxW / 2
        var originY = rect.maxY + 10
        if originY + boxH > bounds.maxY - 8 {
            originY = max(8, rect.minY - boxH - 10)
        }
        originX = min(max(8, originX), bounds.maxX - boxW - 8)
        let box = NSRect(x: originX, y: originY, width: boxW, height: boxH)
        NSColor.black.withAlphaComponent(0.82).setFill()
        NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7).fill()
        (text as NSString).draw(at: NSPoint(x: box.minX + padX, y: box.minY + padY), withAttributes: attrs)
    }
}
