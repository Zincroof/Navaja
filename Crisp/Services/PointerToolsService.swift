import AppKit

/// Finds the pointer with a spotlight, and moves it to the active window or the next display.
/// Needs no permission, and nothing runs between uses.
@MainActor
final class PointerToolsService {
    static let shared = PointerToolsService()
    private init() {}

    private var overlays: [NSWindow] = []
    private var timer: Timer?
    private static let duration: TimeInterval = 1.6

    func findPointer() {
        guard overlays.isEmpty else { hideSpotlight(); return }
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.level = .screenSaver
            window.ignoresMouseEvents = true
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            window.contentView = SpotlightView(frame: NSRect(origin: .zero, size: screen.frame.size))
            window.setFrame(screen.frame, display: false)
            window.orderFrontRegardless()
            overlays.append(window)
        }
        let start = Date()
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        update(elapsed: 0, still: still)
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let elapsed = Date().timeIntervalSince(start)
                if elapsed >= Self.duration { self?.hideSpotlight() } else { self?.update(elapsed: elapsed, still: still) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func update(elapsed: TimeInterval, still: Bool) {
        let closing = still ? 1 : min(1, elapsed / 0.35)
        let radius = 70 + (1 - closing) * (1 - closing) * 500
        let fade = min(1, (Self.duration - elapsed) / 0.3)
        for window in overlays {
            guard let view = window.contentView as? SpotlightView else { continue }
            view.show(center: window.convertPoint(fromScreen: NSEvent.mouseLocation), radius: radius, strength: 0.6 * fade)
        }
    }

    private func hideSpotlight() {
        timer?.invalidate()
        timer = nil
        overlays.forEach { $0.orderOut(nil) }
        overlays = []
    }

    func moveToActiveWindow() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        let windows = list.compactMap { info -> QuickToolsCore.Window? in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return QuickToolsCore.Window(pid: pid, layer: layer, alpha: info[kCGWindowAlpha as String] as? Double ?? 1, bounds: rect)
        }
        move(to: QuickToolsCore.centerOfFrontWindow(pid: app.processIdentifier, in: windows))
    }

    func moveToNextDisplay() {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success, let point = CGEvent(source: nil)?.location else { return }
        move(to: QuickToolsCore.pointOnNextDisplay(from: point, displays: ids.prefix(Int(count)).map(CGDisplayBounds)))
    }

    private func move(to point: CGPoint?) {
        guard let point else { NSSound.beep(); return }
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(1)  // without this the pointer sticks for a moment
    }
}

private final class SpotlightView: NSView {
    private var center = NSPoint.zero
    private var radius: CGFloat = 0
    private var strength: CGFloat = 0

    func show(center: NSPoint, radius: CGFloat, strength: CGFloat) {
        self.center = center
        self.radius = radius
        self.strength = strength
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let hole = NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        let path = NSBezierPath(rect: bounds)
        path.append(NSBezierPath(ovalIn: hole))
        path.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(strength).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(min(1, strength * 1.6)).setStroke()
        let ring = NSBezierPath(ovalIn: hole)
        ring.lineWidth = 3
        ring.stroke()
    }
}
