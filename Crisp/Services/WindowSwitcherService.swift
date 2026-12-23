import AppKit
import SwiftUI

/// Every open window in one list. Hold the shortcut's keys, press again for the next, let go to switch.
/// Looks at windows only when it opens, and nothing runs after it closes.
@MainActor
final class WindowSwitcherService: ObservableObject {
    static let shared = WindowSwitcherService()
    private init() {}

    @Published private(set) var entries: [WindowList.Entry] = []
    @Published private(set) var selected = 0

    private var windows: [Int: AXWindow] = [:]
    private var icons: [pid_t: NSImage] = [:]
    private var panel: SwitcherPanel?
    private var timer: Timer?
    private var wasActive = false
    private var pointerAtStart = NSPoint.zero
    /// What is held down. Empty when opened with a button: then Return or a click chooses.
    private var held: NSEvent.ModifierFlags = []

    var isOpen: Bool { panel != nil }

    /// From the shortcut: opens, or goes on to the next.
    func press() {
        if isOpen { return move(by: 1) }
        let flags = SettingsService.shared.actionShortcuts[.switchWindows].map { $0.carbonModifiers } ?? 0
        var held: NSEvent.ModifierFlags = []
        if flags & KeyboardShortcut.carbonCommand != 0 { held.insert(.command) }
        if flags & KeyboardShortcut.carbonOption != 0 { held.insert(.option) }
        if flags & KeyboardShortcut.carbonControl != 0 { held.insert(.control) }
        open(holding: held)
    }

    func open(holding held: NSEvent.ModifierFlags = []) {
        guard !isOpen else { return }
        guard AXIsProcessTrusted() else {
            Accessibility.ask()
            QuickToast.show(String(localized: "The Window Switcher needs Accessibility"), symbol: "macwindow.on.rectangle", seconds: 3)
            return
        }
        load()
        guard !entries.isEmpty else {
            QuickToast.show(String(localized: "No open windows"), symbol: "macwindow")
            return
        }
        selected = WindowList.start(entries, front: NSWorkspace.shared.frontmostApplication?.processIdentifier)
        self.held = held
        pointerAtStart = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointerAtStart, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let size = CGSize(width: 560, height: min(WindowSwitcherView.height(entries.count), area.height * 0.8))
        let new = SwitcherPanel(contentRect: CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height))
        new.contentView = NSHostingView(rootView: WindowSwitcherView().frame(width: size.width, height: size.height))
        panel = new
        wasActive = NSApp.isActive
        guard !held.isEmpty else { return new.makeKeyAndOrderFront(nil) }
        // A quick press switches without showing the list.
        new.alphaValue = 0
        new.makeKeyAndOrderFront(nil)
        let start = Date()
        let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let panel = self.panel else { return }
                let now = NSEvent.ModifierFlags(rawValue: UInt(CGEventSource.flagsState(.combinedSessionState).rawValue))
                if !now.isSuperset(of: self.held) { return self.choose() }
                if panel.alphaValue == 0, Date().timeIntervalSince(start) > 0.12 { panel.alphaValue = 1 }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func close() {
        timer?.invalidate()
        timer = nil
        guard let panel else { return }
        self.panel = nil  // first: closing makes it lose the keyboard, which closes it too
        // Before it goes, or another open window of Navaja gets the keyboard and not the app in front.
        if !wasActive { NSApp.deactivate() }
        panel.orderOut(nil)
        entries = []; windows = [:]; icons = [:]
    }

    func move(by offset: Int) { selected = WindowList.step(selected, by: offset, count: entries.count) }

    /// Only once the pointer has moved, not because the list opened under it.
    func point(at index: Int) {
        if NSEvent.mouseLocation != pointerAtStart { selected = index }
    }

    func choose(_ index: Int? = nil) {
        let index = index ?? selected
        guard entries.indices.contains(index) else { return close() }
        let entry = entries[index], window = windows[entry.id]
        close()
        if entry.state == .hidden { NSRunningApplication(processIdentifier: entry.pid)?.unhide() }
        guard let window else { return AXWindow.bringAppForward(entry.pid) }
        if entry.state == .minimized { window.restore() }
        window.bringForward()
    }

    func icon(_ pid: pid_t) -> NSImage? { icons[pid] }

    // MARK: - The windows

    func load() {
        entries = []; windows = [:]; icons = [:]
        let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var owners: Set<pid_t> = [], depth: [CGWindowID: Int] = [:]
        for info in all where info[kCGWindowLayer as String] as? Int == 0 {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, let id = info[kCGWindowNumber as String] as? CGWindowID else { continue }
            owners.insert(pid)
            if info[kCGWindowIsOnscreen as String] as? Bool == true { depth[id] = depth.count }
        }
        var found: [WindowList.Entry] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated && owners.contains(app.processIdentifier) {
            let pid = app.processIdentifier, name = app.localizedName ?? app.bundleIdentifier ?? ""
            guard pid != getpid() else { continue }
            let own = AXWindow.all(of: pid).filter(\.isStandard)
            for window in own {
                let id = found.count
                windows[id] = window
                let state: WindowList.State = app.isHidden ? .hidden : window.isMinimized ? .minimized : .open
                found.append(.init(id: id, pid: pid, app: name, title: window.title ?? "", state: state, depth: window.id.flatMap { depth[$0] }))
            }
            // macOS does not list windows on other desktops one by one, so the app stands for them.
            if own.isEmpty, QuitOnCloseService.hasWindowElsewhere(pid) {
                found.append(.init(id: found.count, pid: pid, app: name, title: "", state: .otherDesktop, depth: nil))
            }
            if found.last?.pid == pid { icons[pid] = app.icon }
        }
        entries = WindowList.sorted(found)
    }
}

private final class SwitcherPanel: NSPanel {
    init(contentRect: CGRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        title = String(localized: "Window Switcher")
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        WindowSwitcherService.shared.close()
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown else { return super.sendEvent(event) }
        let switcher = WindowSwitcherService.shared
        switch event.keyCode {
        case 48: switcher.move(by: event.modifierFlags.contains(.shift) ? -1 : 1)  // Tab
        case 125, 124: switcher.move(by: 1)  // down, right
        case 126, 123: switcher.move(by: -1)  // up, left
        case 36, 76: switcher.choose()  // Return, Enter
        case 53: switcher.close()  // Esc
        default: break
        }
    }
}
