import AppKit

/// Draws a ring around each click, for demos and recordings. Listens for clicks only while turned on,
/// and needs no permission because it never sees the keyboard.
@MainActor
final class ClickRingsService: ObservableObject {
    static let shared = ClickRingsService()
    private init() {}

    /// Never remembered: a demo tool should not come back on by itself.
    @Published var isEnabled = false { didSet { if isEnabled != oldValue { update() } } }

    private var monitors: [Any] = []

    private func update() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        guard isEnabled else { return }
        let kinds: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { event in
            let isLeft = event.type == .leftMouseDown
            MainActor.assumeIsolated { Self.ring(isLeft: isLeft) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { event in
            let isLeft = event.type == .leftMouseDown
            MainActor.assumeIsolated { Self.ring(isLeft: isLeft) }
            return event
        }) { monitors.append(local) }
    }

    private static func ring(isLeft: Bool) {
        let size: CGFloat = 72, point = NSEvent.mouseLocation
        let window = NSWindow(contentRect: NSRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .screenSaver
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let view = NSView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        view.wantsLayer = true
        let color = isLeft ? NSColor.controlAccentColor : NSColor.systemOrange
        let circle = CAShapeLayer()
        circle.frame = view.bounds
        circle.path = CGPath(ellipseIn: view.bounds.insetBy(dx: 5, dy: 5), transform: nil)
        circle.fillColor = color.withAlphaComponent(0.18).cgColor
        circle.strokeColor = color.cgColor
        circle.lineWidth = 4
        circle.opacity = 0
        view.layer?.addSublayer(circle)
        window.contentView = view
        window.orderFrontRegardless()

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 0.35
        grow.toValue = 1
        let both = CAAnimationGroup()
        both.animations = [fade, grow]
        both.duration = 0.45
        both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        circle.add(both, forKey: nil)
        Task {
            try? await Task.sleep(for: .milliseconds(480))
            window.orderOut(nil)
        }
    }
}
