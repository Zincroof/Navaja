import AppKit
import ImageIO

/// Mouse Jump: a small map of every display. A click on it moves the pointer there.
/// Needs no permission, and nothing stays in memory after it closes.
@MainActor
final class MouseJumpService: NSObject, NSWindowDelegate {
    static let shared = MouseJumpService()
    private static let most = CGSize(width: 760, height: 420)

    private var panel: NSPanel?
    private var wasActive = false

    func toggle() { panel == nil ? open() : close() }

    private func open() {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success, let pointer = CGEvent(source: nil)?.location,
              let map = JumpMap(displays: ids.prefix(Int(count)).map(CGDisplayBounds), fitting: Self.most) else { return NSSound.beep() }
        let view = JumpMapView(map: map, windows: Self.windows(), pointer: pointer)
        view.jump = { [weak self] point in
            self?.close()
            if let point { PointerToolsService.shared.move(to: point) }
        }
        let panel = JumpPanel(contentRect: frame(for: map.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = view
        panel.delegate = self
        panel.acceptsMouseMovedEvents = true
        wasActive = NSApp.isActive
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)
        self.panel = panel
        loadWallpapers(into: view)
    }

    private func close() {
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        // Before it goes, or another open window of Navaja gets the keyboard and not the app in front.
        if !wasActive { NSApp.deactivate() }
        panel.orderOut(nil)
    }

    /// A click anywhere else.
    func windowDidResignKey(_ notification: Notification) { close() }

    /// Around the pointer, inside its display.
    private func frame(for size: CGSize) -> NSRect {
        let pointer = NSEvent.mouseLocation
        let area = (NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
        return NSRect(x: max(area.minX + 8, min(pointer.x - size.width / 2, area.maxX - size.width - 8)),
                      y: max(area.minY + 8, min(pointer.y - size.height / 2, area.maxY - size.height - 8)), width: size.width, height: size.height)
    }

    /// Ordinary windows, from back to front.
    private static func windows() -> [CGRect] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info -> CGRect? in
            guard info[kCGWindowLayer as String] as? Int == 0, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width > 60, rect.height > 60 else { return nil }
            return rect
        }.reversed()
    }

    private func loadWallpapers(into view: JumpMapView) {
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let url = NSWorkspace.shared.desktopImageURL(for: screen) else { continue }
            let bounds = CGDisplayBounds(id)
            Task { [weak view] in
                let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                    // A video or a color has no picture. The map then keeps its plain gray.
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 900
                    ] as CFDictionary)
                }.value
                if let image { view?.wallpapers.append((bounds, image)) }
            }
        }
    }
}

private final class JumpPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class JumpMapView: NSView {
    private let map: JumpMap
    private let windows: [CGRect]
    private let pointer: CGPoint
    private var hover: CGPoint?
    /// Where to go, nil to stay.
    var jump: (CGPoint?) -> Void = { _ in }
    var wallpapers: [(display: CGRect, image: CGImage)] = [] { didSet { needsDisplay = true } }

    init(map: JumpMap, windows: [CGRect], pointer: CGPoint) {
        self.map = map
        self.windows = windows
        self.pointer = pointer
        super.init(frame: NSRect(origin: .zero, size: map.size))
        let blur = NSVisualEffectView(frame: bounds)
        blur.material = .hudWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 14
        blur.layer?.masksToBounds = true
        let drawing = Drawing(frame: bounds)
        drawing.owner = self
        addSubview(blur)
        addSubview(drawing)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
        setAccessibilityRole(.image)
        setAccessibilityLabel(String(localized: "Map of your displays. Press a number to move the pointer to that display."))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var needsDisplay: Bool { didSet { subviews.last?.needsDisplay = true } }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseMoved(with event: NSEvent) { hover = convert(event.locationInWindow, from: nil); needsDisplay = true }
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }
    override func mouseUp(with event: NSEvent) { jump(map.target(of: convert(event.locationInWindow, from: nil))) }
    override func rightMouseUp(with event: NSEvent) { jump(nil) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { return jump(nil) }
        guard let number = event.charactersIgnoringModifiers.flatMap(Int.init), let center = map.center(ofDisplay: number) else { return NSSound.beep() }
        jump(center)
    }

    private final class Drawing: NSView {
        weak var owner: JumpMapView?
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) { owner?.drawMap() }
    }

    private func drawMap() {
        for (index, display) in map.displays.enumerated() {
            let place = map.place(of: display).insetBy(dx: 1.5, dy: 1.5), shape = NSBezierPath(roundedRect: place, xRadius: 5, yRadius: 5)
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            NSColor(white: 0.35, alpha: 1).setFill()
            place.fill()
            if let image = wallpapers.first(where: { $0.display == display })?.image {
                // Fills the display, as macOS shows it.
                let zoom = max(place.width / Double(image.width), place.height / Double(image.height))
                let size = NSSize(width: Double(image.width) * zoom, height: Double(image.height) * zoom)
                NSImage(cgImage: image, size: size).draw(
                    in: NSRect(x: place.midX - size.width / 2, y: place.midY - size.height / 2, width: size.width, height: size.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            for window in windows where window.intersects(display) {
                let frame = NSBezierPath(roundedRect: map.place(of: window).insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
                NSColor.windowBackgroundColor.withAlphaComponent(0.72).setFill()
                frame.fill()
                NSColor.labelColor.withAlphaComponent(0.35).setStroke()
                frame.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()
            NSColor.white.withAlphaComponent(0.5).setStroke()
            shape.stroke()
            if map.displays.count > 1 { drawNumber(index + 1, in: place) }
        }
        dot(at: map.place(of: pointer), radius: 4, color: .systemRed)
        if let hover { dot(at: map.place(of: map.target(of: hover)), radius: 5, color: .controlAccentColor) }
    }

    private func drawNumber(_ number: Int, in place: NSRect) {
        let text = NSAttributedString(string: "\(number)", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white])
        let size = text.size(), badge = NSRect(x: place.minX + 6, y: place.minY + 6, width: 22, height: 22)
        NSColor.black.withAlphaComponent(0.6).setFill()
        NSBezierPath(ovalIn: badge).fill()
        text.draw(at: NSPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2))
    }

    private func dot(at point: CGPoint, radius: Double, color: NSColor) {
        let path = NSBezierPath(ovalIn: NSRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
        color.setFill()
        path.fill()
        NSColor.white.setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}
