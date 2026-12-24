import AppKit
import SwiftUI

/// Radial Menu: a ring of apps and tools around the pointer. Exists only while it is open, and needs no permission.
@MainActor
final class RadialMenuService: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = RadialMenuService()
    private enum Keys { static let on = "navaja.radialMenu.enabled", items = "navaja.radialMenu.items" }

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            if !isEnabled { close() }
        }
    }
    @Published var items = UserDefaults.standard.data(forKey: Keys.items).map(RadialItem.read) ?? RadialItem.first {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: Keys.items) }
    }
    /// The one the pointer is over.
    @Published fileprivate(set) var chosen: Int?

    /// The mouse button that is held down for it.
    private(set) var heldButton: Int?
    private var panel: NSPanel?
    private var center = CGPoint.zero
    private var opened = Date()
    private var wasActive = false

    // MARK: Opening

    /// The shortcut went down.
    func press() { panel == nil ? open() : close() }

    /// The shortcut or the button came up again.
    func release() {
        guard panel != nil else { return }
        look(at: NSEvent.mouseLocation)
        switch RadialMenu.release(over: chosen, after: Date().timeIntervalSince(opened)) {
        case .choose(let index): choose(index)
        case .stay: break
        case .close: close()
        }
    }

    func press(button: Int) {
        guard isEnabled else { return }
        heldButton = button
        Task { press() }
    }

    func release(button: Int) {
        guard heldButton == button else { return }
        heldButton = nil
        Task { release() }
    }

    /// While a button is held, windows do not hear where the pointer goes.
    func dragged() { if panel != nil { look(at: NSEvent.mouseLocation) } }

    private func open() {
        guard isEnabled else { return }
        guard !items.isEmpty else { return ToolWindow.shared.open("radial-menu") }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main else { return }
        center = RadialMenu.center(for: pointer, in: screen.visibleFrame)
        // At the edge of the screen the pointer goes to the middle of the ring, or it would point at something already.
        if hypot(center.x - pointer.x, center.y - pointer.y) > 1, let main = NSScreen.screens.first {
            PointerToolsService.shared.move(to: CGPoint(x: center.x, y: main.frame.maxY - center.y))
        }
        chosen = nil
        opened = Date()
        let side = RadialMenu.outer * 2 + 40
        let panel = RadialPanel(contentRect: NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let view = RadialHost(frame: NSRect(x: 0, y: 0, width: side, height: side))
        panel.contentView = view
        panel.delegate = self
        panel.acceptsMouseMovedEvents = true
        wasActive = NSApp.isActive
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(view)
        self.panel = panel
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        heldButton = nil
        panel.delegate = nil
        // Before it goes, or another open window of Navaja gets the keyboard and not the app in front.
        if !wasActive { NSApp.deactivate() }
        panel.orderOut(nil)
    }

    /// A click anywhere else.
    func windowDidResignKey(_ notification: Notification) { close() }

    // MARK: Choosing

    fileprivate func look(at point: CGPoint) {
        let new = RadialMenu.item(at: point.x - center.x, center.y - point.y, count: items.count)
        if new != chosen { chosen = new }
    }

    fileprivate func move(by step: Int) { chosen = chosen.map { ($0 + step + items.count) % items.count } ?? (step > 0 ? 0 : items.count - 1) }

    fileprivate func choose(_ index: Int?) {
        let item = index.flatMap { items.indices.contains($0) ? items[$0] : nil }
        close()
        guard let item else { return }
        // First the app in front gets the keyboard back, which pasting and moving windows need.
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            run(item)
        }
    }

    private func run(_ item: RadialItem) {
        switch item.kind {
        case .action: if let action = item.action { HotkeyService.shared.run(action) }
        case .web: if let url = URL(string: item.value) { NSWorkspace.shared.open(url) }
        case .file:
            guard FileManager.default.fileExists(atPath: item.value) else { return missing(item) }
            NSWorkspace.shared.open(URL(fileURLWithPath: item.value))
        case .app:
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.value) else { return missing(item) }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func missing(_ item: RadialItem) { QuickToast.show(String(localized: "\(item.title) is no longer there"), symbol: "questionmark.folder", seconds: 2) }
}

private final class RadialPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Hears the pointer and the keys. What it shows is drawn by the ring inside.
private final class RadialHost: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        let ring = NSHostingView(rootView: LiveRadialRing())
        ring.frame = bounds
        addSubview(ring)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { RadialMenuService.shared.look(at: NSEvent.mouseLocation) }
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
    override func rightMouseUp(with event: NSEvent) { RadialMenuService.shared.close() }

    override func mouseUp(with event: NSEvent) {
        RadialMenuService.shared.look(at: NSEvent.mouseLocation)
        RadialMenuService.shared.choose(RadialMenuService.shared.chosen)
    }

    override func keyDown(with event: NSEvent) {
        let service = RadialMenuService.shared
        switch event.keyCode {
        case 53: service.close()
        case 123, 126: service.move(by: -1)
        case 124, 125, 48: service.move(by: 1)
        case 36, 76, 49: service.choose(service.chosen)
        default:
            // The keys of the shortcut itself repeat while it is held.
            guard !event.isARepeat, let number = event.charactersIgnoringModifiers.flatMap(Int.init), service.items.indices.contains(number - 1) else { return }
            service.choose(number - 1)
        }
    }
}
