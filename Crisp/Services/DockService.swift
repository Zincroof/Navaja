import AppKit
import SwiftUI

/// Dock Clicks: a click on the app in front puts its windows away, and another brings them back.
/// Dock Previews: point at an app in the Dock to see its windows.
/// Hears the pointer only while one of them is on, and asks the Dock only near the edges of a display.
@MainActor
final class DockService: ObservableObject {
    static let shared = DockService()
    private enum Keys {
        static let clicks = "navaja.dock.clicks", hides = "navaja.dock.hides", previews = "navaja.dock.previews", pictures = "navaja.dock.pictures"
    }

    @Published var clicksEnabled = UserDefaults.standard.bool(forKey: Keys.clicks) { didSet { changed(Keys.clicks, clicksEnabled, oldValue) } }
    /// Hides the app instead of minimizing its windows.
    @Published var hidesApp = UserDefaults.standard.bool(forKey: Keys.hides) { didSet { UserDefaults.standard.set(hidesApp, forKey: Keys.hides) } }
    @Published var previewsEnabled = UserDefaults.standard.bool(forKey: Keys.previews) { didSet { changed(Keys.previews, previewsEnabled, oldValue) } }
    @Published var showsPictures = UserDefaults.standard.bool(forKey: Keys.pictures) {
        didSet {
            UserDefaults.standard.set(showsPictures, forKey: Keys.pictures)
            if showsPictures, !oldValue, !WindowPictures.isAllowed { WindowPictures.ask() }
        }
    }

    private struct Item {
        let element: AXUIElement
        let icon: CGRect
        let app: NSRunningApplication
    }
    private struct Press { let item: Item, isInFront: Bool, open: [AXWindow], time: Date }

    private var clickMonitor: Any?
    private var moveMonitor: Any?
    private var press: Press?
    private var putAway: [pid_t: [AXWindow]] = [:]
    private var dock: (pid: pid_t, element: AXUIElement)?

    private init() {}

    private func changed(_ key: String, _ new: Bool, _ old: Bool) {
        UserDefaults.standard.set(new, forKey: key)
        guard new != old else { return }
        if new, !AXIsProcessTrusted() { Accessibility.ask() }
        update()
    }

    func update() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        if let moveMonitor { NSEvent.removeMonitor(moveMonitor) }
        clickMonitor = nil; moveMonitor = nil; press = nil
        if !clicksEnabled { putAway = [:] }
        if !previewsEnabled { closePreview() }
        guard clicksEnabled || previewsEnabled else { dock = nil; return }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown]) { event in
            MainActor.assumeIsolated { DockService.shared.clicked(event) }
        }
        guard previewsEnabled else { return }
        moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
            MainActor.assumeIsolated { DockService.shared.moved() }
        }
    }

    // MARK: - The Dock

    private static func pointer() -> CGPoint {
        let place = NSEvent.mouseLocation
        return CGPoint(x: place.x, y: (NSScreen.screens.first?.frame.height ?? 0) - place.y)
    }

    private static func display(at point: CGPoint) -> CGRect? {
        var id = CGMainDisplayID(), count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 1, &id, &count) == .success, count > 0 else { return nil }
        return CGDisplayBounds(id)
    }

    /// What the Dock has at this point. Takes well under a millisecond.
    private func element(at point: CGPoint) -> AXUIElement? {
        guard let display = Self.display(at: point), DockLayout.isNear(point, display: display), AXIsProcessTrusted() else { return nil }
        for _ in 0..<2 {
            if dock == nil, let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier {
                let element = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(element, 0.2)
                dock = (pid, element)
            }
            guard let dock else { return nil }
            var found: AXUIElement?
            switch AXUIElementCopyElementAtPosition(dock.element, Float(point.x), Float(point.y), &found) {
            case .success: return found
            case .invalidUIElement, .cannotComplete: self.dock = nil  // the Dock was started again
            default: return nil
            }
        }
        return nil
    }

    /// The running app of an icon. Folders, the Trash and closed apps have none.
    private static func item(_ element: AXUIElement) -> Item? {
        guard AXWindow.text(element, kAXSubroleAttribute) == "AXApplicationDockItem", let url = AXWindow.url(element),
              let icon = AXWindow(element: element).frame else { return nil }
        let path = url.standardizedFileURL.path
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.standardizedFileURL.path == path && !$0.isTerminated }) else { return nil }
        return Item(element: element, icon: icon, app: app)
    }

    private static func windows(of pid: pid_t) -> [AXWindow] { AXWindow.all(of: pid).filter(\.isStandard) }

    // MARK: - Clicks

    private func clicked(_ event: NSEvent) {
        if event.type != .leftMouseUp {
            // The Dock's own menu and the click itself come before a preview.
            quiet = hovered
            closePreview()
        }
        guard clicksEnabled else { return }
        switch event.type {
        case .leftMouseDown:
            press = nil
            guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
                  let item = element(at: Self.pointer()).flatMap(Self.item), item.app.processIdentifier != getpid() else { return }
            let open = item.app.isHidden ? [] : Self.windows(of: item.app.processIdentifier).filter { !$0.isMinimized && !$0.isFullScreen }
            press = Press(item: item, isInFront: item.app.isActive, open: open, time: Date())
        case .leftMouseUp:
            guard let press else { return }
            self.press = nil
            // Held longer, the Dock shows its menu. Moved away, the icon is dragged.
            guard Date().timeIntervalSince(press.time) < 0.45, let now = element(at: Self.pointer()), CFEqual(now, press.item.element) else { return }
            Task {
                try? await Task.sleep(for: .seconds(0.15))  // after what the Dock does itself
                finish(press)
            }
        default: press = nil
        }
    }

    private func finish(_ press: Press) {
        let app = press.item.app, pid = app.processIdentifier
        putAway = putAway.filter { NSRunningApplication(processIdentifier: $0.key) != nil }
        switch DockLayout.click(isInFront: press.isInFront, open: press.open.count, putAway: putAway[pid]?.count ?? 0) {
        case .nothing: putAway[pid] = nil
        case .putAway where hidesApp: app.hide()
        case .putAway:
            press.open.forEach { $0.minimize() }
            putAway[pid] = press.open
        case .bringBack:
            putAway.removeValue(forKey: pid)?.reversed().forEach { $0.restore() }
        }
    }

    // MARK: - Previews

    struct Window: Identifiable {
        let id: Int
        let window: AXWindow
        let title: String
        let isMinimized: Bool
    }

    @Published private(set) var windows: [Window] = []
    @Published private(set) var pictures: [Int: CGImage] = [:]
    @Published private(set) var columns = 1
    private(set) var app: NSRunningApplication?

    private var hovered: AXUIElement?
    /// Just clicked: no preview until the pointer goes to another icon.
    private var quiet: AXUIElement?
    private var opening: Task<Void, Never>?
    private var pictureTask: Task<Void, Never>?
    private var panel: NSPanel?
    private var place: (icon: CGRect, panel: CGRect, display: CGRect)?
    private var timer: Timer?

    private func moved() {
        let new = element(at: Self.pointer())
        if let new, let hovered, CFEqual(new, hovered) { return }
        if new == nil, hovered == nil { return }
        hovered = new
        opening?.cancel()
        guard let new else { quiet = nil; return }
        if let quiet, CFEqual(quiet, new) { return }
        quiet = nil
        // On from one app to the next goes faster.
        let wait = panel == nil ? 0.35 : 0.08
        opening = Task {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, NSEvent.pressedMouseButtons == 0 else { return }
            if let item = Self.item(new) { openPreview(item) } else { closePreview() }
        }
    }

    private func openPreview(_ item: Item) {
        pictureTask?.cancel()
        let found = Self.windows(of: item.app.processIdentifier).prefix(12)
        guard !found.isEmpty, let display = Self.display(at: Self.pointer()) else { return closePreview() }
        app = item.app
        pictures = [:]
        windows = found.enumerated().map { Window(id: $0.offset, window: $0.element, title: $0.element.title ?? "", isMinimized: $0.element.isMinimized) }
        lay(icon: item.icon, display: display)
        takePictures()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                let service = DockService.shared
                guard let place = service.place, !DockLayout.isKept(DockService.pointer(), icon: place.icon, panel: place.panel) else { return }
                service.closePreview()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private var usesPictures: Bool { showsPictures && WindowPictures.isAllowed }

    private func lay(icon: CGRect, display: CGRect) {
        columns = DockLayout.columns(windows.count, pictures: usesPictures, display: display)
        let frame = DockLayout.panel(DockLayout.size(windows.count, pictures: usesPictures, display: display), icon: icon, display: display)
        place = (icon, frame, display)
        let panel = panel ?? {
            let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .popUpMenu
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            panel.contentView = FirstClickView(rootView: DockPreviewView())
            self.panel = panel
            return panel
        }()
        panel.setFrame(WindowLayout.flipped(frame, primaryHeight: NSScreen.screens.first?.frame.height ?? 0), display: true)
        panel.orderFrontRegardless()
    }

    private func takePictures() {
        guard usesPictures else { return }
        let ids = Dictionary(windows.compactMap { one in one.window.id.map { ($0, one.id) } }, uniquingKeysWith: { first, _ in first })
        let wanted = windows.compactMap(\.window.id)
        pictureTask = Task {
            await WindowPictures.take(wanted, size: CGSize(width: DockLayout.card.width, height: DockLayout.card.height)) { id, image in
                if let own = ids[id] { DockService.shared.pictures[own] = image }
            }
        }
    }

    func closePreview() {
        opening?.cancel()
        pictureTask?.cancel()
        timer?.invalidate()
        timer = nil
        guard let panel else { return }
        self.panel = nil
        panel.orderOut(nil)
        place = nil; app = nil; windows = []; pictures = [:]
    }

    func choose(_ one: Window) {
        let app = app
        closePreview()
        if app?.isHidden == true { app?.unhide() }
        if one.window.isMinimized { one.window.restore() }
        one.window.bringForward()
    }

    /// As its red button does, so the app can still ask to save.
    func close(_ one: Window) {
        one.window.pressClose()
        windows.removeAll { $0.id == one.id }
        if windows.isEmpty { closePreview() } else if let place { lay(icon: place.icon, display: place.display) }
    }
}

/// Navaja is not in front when a preview is clicked. The first click counts.
private final class FirstClickView: NSHostingView<DockPreviewView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
