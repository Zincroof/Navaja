import AppKit
import SwiftUI

/// Every open window in one list. Hold the shortcut's keys, press again for the next, let go to switch.
/// Looks at windows only when it opens, and nothing runs after it closes.
@MainActor
final class WindowSwitcherService: ObservableObject {
    static let shared = WindowSwitcherService()

    private enum Keys {
        static let thumbnails = "navaja.windowSwitcher.thumbnails"
        static let scope = "navaja.windowSwitcher.scope"
    }

    @Published var showsThumbnails: Bool {
        didSet {
            guard showsThumbnails != oldValue else { return }
            UserDefaults.standard.set(showsThumbnails, forKey: Keys.thumbnails)
        }
    }

    @Published var scope: WindowList.Scope {
        didSet {
            guard scope != oldValue else { return }
            UserDefaults.standard.set(scope.rawValue, forKey: Keys.scope)
        }
    }

    @Published private(set) var entries: [WindowList.Entry] = []
    @Published private(set) var selected = 0
    @Published private(set) var thumbnails: [Int: CGImage] = [:]
    @Published private(set) var gridColumns = 1

    private var windows: [Int: AXWindow] = [:]
    private var icons: [pid_t: NSImage] = [:]
    private var panel: SwitcherPanel?
    private var timer: Timer?
    private var pictureTask: Task<Void, Never>?
    private var openGeneration: UInt64 = 0
    private var wasActive = false
    private var pointerAtStart = NSPoint.zero
    /// What is held down. Empty when opened with a button: then Return or a click chooses.
    private var held: NSEvent.ModifierFlags = []

    var isOpen: Bool { panel != nil }
    var usesThumbnails: Bool { showsThumbnails && WindowPictures.isAllowed }

    private init() {
        self.showsThumbnails = UserDefaults.standard.bool(forKey: Keys.thumbnails)
        self.scope = UserDefaults.standard.string(forKey: Keys.scope)
            .flatMap(WindowList.Scope.init(rawValue:)) ?? .all
    }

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
        pointerAtStart = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointerAtStart, $0.frame, false) } ?? NSScreen.main
        let currentDisplayID = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        load(currentDisplayID: currentDisplayID)
        guard !entries.isEmpty else {
            QuickToast.show(String(localized: "No open windows"), symbol: "macwindow")
            return
        }
        selected = WindowList.start(entries, front: NSWorkspace.shared.frontmostApplication?.processIdentifier)
        self.held = held
        guard let area = screen?.visibleFrame else { return }
        let headerHeight: CGFloat = scope == .all ? 0 : 28
        let size: CGSize
        if usesThumbnails {
            let layout = WindowList.gridLayout(
                count: entries.count,
                maxWidth: min(940, area.width * 0.88),
                maxHeight: area.height * 0.82,
                headerHeight: headerHeight
            )
            gridColumns = layout.columns
            size = layout.size
        } else {
            gridColumns = 1
            size = CGSize(width: 560, height: min(WindowSwitcherView.height(entries.count) + headerHeight, area.height * 0.8))
        }
        let new = SwitcherPanel(contentRect: CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height))
        new.contentView = NSHostingView(rootView: WindowSwitcherView().frame(width: size.width, height: size.height))
        panel = new
        openGeneration &+= 1
        wasActive = NSApp.isActive
        takeThumbnailsIfNeeded()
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
        openGeneration &+= 1
        timer?.invalidate()
        timer = nil
        pictureTask?.cancel()
        pictureTask = nil
        guard let panel else { return }
        self.panel = nil  // first: closing makes it lose the keyboard, which closes it too
        // Before it goes, or another open window of Navaja gets the keyboard and not the app in front.
        if !wasActive { NSApp.deactivate() }
        panel.orderOut(nil)
        entries = []; windows = [:]; icons = [:]; thumbnails = [:]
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

    private func takeThumbnailsIfNeeded() {
        pictureTask?.cancel()
        thumbnails = [:]
        guard usesThumbnails else { return }
        var cgToEntry: [CGWindowID: Int] = [:]
        var wanted: [CGWindowID] = []
        for entry in entries where entry.state == .open {
            if let cgID = windows[entry.id]?.id, cgToEntry[cgID] == nil {
                cgToEntry[cgID] = entry.id
                wanted.append(cgID)
            }
        }
        guard !wanted.isEmpty else { return }
        let mapping = cgToEntry
        let generation = openGeneration
        pictureTask = Task { [weak self] in
            await WindowPictures.take(wanted, size: CGSize(width: 200, height: 120)) { cgID, image in
                guard let self, self.isOpen, self.openGeneration == generation, let entryID = mapping[cgID] else { return }
                self.thumbnails[entryID] = image
            }
        }
    }

    // MARK: - The windows

    func load(currentDisplayID: CGDirectDisplayID? = nil) {
        entries = []; windows = [:]; icons = [:]; thumbnails = [:]
        let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let displayBounds: [(id: CGDirectDisplayID, bounds: CGRect)] = NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            return (id, CGDisplayBounds(id))
        }
        var owners: Set<pid_t> = [], depth: [CGWindowID: Int] = [:], displayByWindow: [CGWindowID: CGDirectDisplayID] = [:]
        for info in all where info[kCGWindowLayer as String] as? Int == 0 {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, let id = info[kCGWindowNumber as String] as? CGWindowID else { continue }
            owners.insert(pid)
            if info[kCGWindowIsOnscreen as String] as? Bool == true { depth[id] = depth.count }
            if let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
               let rect = CGRect(dictionaryRepresentation: boundsDict),
               let matched = Self.displayID(for: rect, in: displayBounds) {
                displayByWindow[id] = matched
            }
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
                let cgID = window.id
                found.append(.init(
                    id: id,
                    pid: pid,
                    app: name,
                    title: window.title ?? "",
                    state: state,
                    depth: cgID.flatMap { depth[$0] },
                    displayID: cgID.flatMap { displayByWindow[$0] }
                ))
            }
            // macOS does not list windows on other desktops one by one, so the app stands for them.
            if own.isEmpty, QuitOnCloseService.hasWindowElsewhere(pid) {
                found.append(.init(id: found.count, pid: pid, app: name, title: "", state: .otherDesktop, depth: nil))
            }
            if found.last?.pid == pid { icons[pid] = app.icon }
        }
        let filtered = WindowList.filtered(found, scope: scope, currentDisplayID: currentDisplayID)
        entries = WindowList.sorted(filtered)
    }

    private static func displayID(for rect: CGRect, in displays: [(id: CGDirectDisplayID, bounds: CGRect)]) -> CGDirectDisplayID? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if let exact = displays.first(where: { $0.bounds.contains(center) }) {
            return exact.id
        }
        return displays.max { lhs, rhs in
            let a = lhs.bounds.intersection(rect)
            let b = rhs.bounds.intersection(rect)
            let areaA = a.isNull ? 0 : a.width * a.height
            let areaB = b.isNull ? 0 : b.width * b.height
            return areaA < areaB
        }?.id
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
        case 124: switcher.move(by: 1)  // right
        case 123: switcher.move(by: -1)  // left
        case 125: switcher.move(by: max(1, switcher.gridColumns))  // down
        case 126: switcher.move(by: -max(1, switcher.gridColumns))  // up
        case 36, 76: switcher.choose()  // Return, Enter
        case 53: switcher.close()  // Esc
        default: break
        }
    }
}
