import AppKit
import SwiftUI

/// Window shortcuts, zones for windows dragged with Shift, and windows put back where they
/// were when a set of displays returns. All need Accessibility, which the keys already use.
@MainActor
final class WindowService: ObservableObject {
    static let shared = WindowService()

    private enum Keys {
        static let zones = "crisp.windows.zones"
        static let layout = "crisp.windows.zoneLayout"
        static let edges = "navaja.windows.edges"
        static let gap = "crisp.windows.gap"
        static let memory = "crisp.windows.memory"
    }

    @Published var zonesEnabled = UserDefaults.standard.bool(forKey: Keys.zones) {
        didSet {
            UserDefaults.standard.set(zonesEnabled, forKey: Keys.zones)
            updateDragMonitor()
        }
    }
    @Published var snapsAtEdges = UserDefaults.standard.bool(forKey: Keys.edges) {
        didSet {
            UserDefaults.standard.set(snapsAtEdges, forKey: Keys.edges)
            updateDragMonitor()
        }
    }
    /// macOS 15 and later tile windows at the edges too, unless turned off in Desktop & Dock.
    static var macOSTilesAtEdges: Bool {
        guard #available(macOS 15, *) else { return false }
        let settings = UserDefaults(suiteName: "com.apple.WindowManager")
        return settings?.object(forKey: "EnableTilingByEdgeDrag") as? Bool ?? true || settings?.object(forKey: "EnableTopTilingByEdgeDrag") as? Bool ?? true
    }
    @Published var layout = UserDefaults.standard.string(forKey: Keys.layout).flatMap(ZoneLayout.init) ?? .thirds {
        didSet { UserDefaults.standard.set(layout.rawValue, forKey: Keys.layout) }
    }
    /// Points between windows and at the screen's edges.
    @Published var gap = UserDefaults.standard.double(forKey: Keys.gap) {
        didSet { UserDefaults.standard.set(gap, forKey: Keys.gap) }
    }
    @Published var remembersPositions = UserDefaults.standard.bool(forKey: Keys.memory) {
        didSet {
            UserDefaults.standard.set(remembersPositions, forKey: Keys.memory)
            updateMemory()
        }
    }

    /// Where a window was before the first shortcut or zone moved it.
    private var originals: [CGWindowID: CGRect] = [:]

    private init() {}

    func start() {
        updateDragMonitor()
        updateMemory()
    }

    // MARK: - Shortcuts

    func place(_ placement: WindowPlacement) {
        guard let window = AXWindow.focused, let frame = window.frame, let screen = screen(of: frame) else { NSSound.beep(); return }
        move(window, from: frame, to: placement.frame(for: frame, in: usable(screen), gap: gap))
    }

    /// Fills the screen with a window, or puts it back when it already does.
    func toggleFill(_ window: AXWindow) {
        guard let frame = window.frame, let screen = screen(of: frame) else { return }
        let target = WindowPlacement.maximize.frame(for: frame, in: usable(screen), gap: gap)
        if TweaksCore.isFilled(frame, target: target), let id = window.id, let original = originals.removeValue(forKey: id) {
            window.setFrame(original)
        } else {
            if let id = window.id { originals[id] = nil }  // a size chosen since then is the one to return to
            move(window, from: frame, to: target)
        }
    }

    func moveToNextDisplay() {
        let screens = NSScreen.screens
        guard screens.count > 1, let window = AXWindow.focused, let frame = window.frame,
              let screen = screen(of: frame), let index = screens.firstIndex(of: screen) else { NSSound.beep(); return }
        window.setFrame(WindowLayout.moved(frame, from: usable(screen), to: usable(screens[(index + 1) % screens.count])))
    }

    func restoreOriginal() {
        guard let window = AXWindow.focused, let id = window.id, let frame = originals.removeValue(forKey: id) else { NSSound.beep(); return }
        window.setFrame(frame)
    }

    private func move(_ window: AXWindow, from: CGRect, to: CGRect) {
        if let id = window.id, originals[id] == nil { originals[id] = from }
        if originals.count > 200 { originals.removeAll() }  // ids of windows long closed
        window.setFrame(to)
    }

    private var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
    private func usable(_ screen: NSScreen) -> CGRect { WindowLayout.flipped(screen.visibleFrame, primaryHeight: primaryHeight) }

    private func screen(of frame: CGRect) -> NSScreen? {
        let own = WindowLayout.flipped(frame, primaryHeight: primaryHeight)
        func shared(_ screen: NSScreen) -> CGFloat {
            let both = screen.frame.intersection(own)
            return both.isNull ? 0 : both.width * both.height
        }
        return NSScreen.screens.max { shared($0) < shared($1) }
    }

    // MARK: - Zones

    private var monitor: Any?
    /// The window being dragged and its frame when the drag was first seen.
    private var drag: (window: AXWindow, start: CGRect, moving: Bool)?
    private var overlay: NSPanel?
    private var target: (screen: NSScreen, zones: [CGRect], index: Int)?

    private func updateDragMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        endDrag()
        guard zonesEnabled || snapsAtEdges else { return }
        // Heard only while a mouse button is down.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
    }

    private func handle(_ event: NSEvent) {
        if event.type == .leftMouseUp { return drop() }
        let usesZones = zonesEnabled && event.modifierFlags.contains(.shift)
        guard usesZones || snapsAtEdges else { return endDrag() }
        if drag == nil {
            guard let window = AXWindow.focused, let frame = window.frame else { return }
            drag = (window, frame, false)
        }
        guard var current = drag else { return }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) else { return }
        guard let new = usesZones ? zone(at: pointer, on: screen) : edge(at: pointer, on: screen) else {
            target = nil
            overlay?.orderOut(nil)
            return
        }
        if !current.moving {
            // Selecting text drags too; only a window that moves counts.
            guard let now = current.window.frame, now.origin != current.start.origin, now.size == current.start.size else { return }
            current.moving = true
            drag = current
        }
        if target?.screen != screen || target?.zones != new.zones || target?.index != new.index {
            target = (screen, new.zones, new.index)
            show(on: screen, zones: new.zones, selected: new.index)
        }
    }

    private func edge(at pointer: NSPoint, on screen: NSScreen) -> (zones: [CGRect], index: Int)? {
        func flipped(_ rect: CGRect) -> CGRect { WindowLayout.flipped(rect, primaryHeight: primaryHeight) }
        let zone = EdgeSnap.zone(at: CGPoint(x: pointer.x, y: primaryHeight - pointer.y), on: flipped(screen.frame),
                                 others: NSScreen.screens.filter { $0 != screen }.map { flipped($0.frame) })
        return zone.map { ([$0], 0) }
    }

    private func zone(at pointer: NSPoint, on screen: NSScreen) -> (zones: [CGRect], index: Int)? {
        let area = screen.visibleFrame
        let point = CGPoint(x: min(0.9999, max(0, (pointer.x - area.minX) / area.width)),
                            y: min(0.9999, max(0, (area.maxY - pointer.y) / area.height)))
        return layout.index(at: point).map { (layout.zones, $0) }
    }

    private func drop() {
        guard let drag, drag.moving, let target else { return endDrag() }
        let frame = WindowLayout.frame(target.zones[target.index], in: usable(target.screen), gap: gap)
        endDrag()
        // After the app has finished its own drag.
        Task {
            try? await Task.sleep(nanoseconds: 60_000_000)
            self.move(drag.window, from: drag.start, to: frame)
        }
    }

    private func endDrag() {
        drag = nil
        target = nil
        overlay?.orderOut(nil)
    }

    private func show(on screen: NSScreen, zones: [CGRect], selected: Int) {
        let panel = overlay ?? {
            let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
            overlay = panel
            return panel
        }()
        panel.contentView = NSHostingView(rootView: ZoneOverlay(zones: zones, gap: gap, selected: selected))
        panel.setFrame(screen.visibleFrame, display: true)
        panel.orderFrontRegardless()
    }

    // MARK: - Remembered positions

    private var saved: [String: [CGWindowID: (pid: pid_t, frame: CGRect)]] = [:]
    private var current = ""
    /// Windows on another Space, which Accessibility lists only once that Space is shown.
    private var waiting: [CGWindowID: (pid: pid_t, frame: CGRect)] = [:]
    private var snapshotTask: Task<Void, Never>?
    private var settleTask: Task<Void, Never>?
    private var screenToken: NSObjectProtocol?

    private func updateMemory() {
        snapshotTask?.cancel()
        settleTask?.cancel()
        if let screenToken { NotificationCenter.default.removeObserver(screenToken) }
        screenToken = nil
        guard remembersPositions, AXWindow.hasIDs else {
            FrontWindowObserver.shared.listen("windowMemory", nil)
            saved = [:]
            waiting = [:]
            return
        }
        current = Self.displaySet()
        screenToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.displaysChanged() } }
        FrontWindowObserver.shared.listen("windowMemory") { [weak self] change in
            guard let self else { return }
            if change == .front, !self.waiting.isEmpty { self.restoreWaiting() }
            self.snapshotSoon()
        }
        snapshotSoon()
    }

    /// Displays and their sizes: the same set at another resolution has its own positions.
    private static func displaySet() -> String {
        NSScreen.screens.map { screen in
            let uuid = CGDisplayCreateUUIDFromDisplayID(screen.displayID)?.takeRetainedValue()
            let name = uuid.map { CFUUIDCreateString(nil, $0) as String } ?? "?"
            return "\(name) \(Int(screen.frame.width))x\(Int(screen.frame.height))"
        }.sorted().joined(separator: "|")
    }

    private func snapshotSoon() {
        guard settleTask == nil else { return }
        snapshotTask?.cancel()
        snapshotTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { self?.snapshot() }
        }
    }

    private func snapshot() {
        // macOS has already moved the windows if the displays changed without word yet.
        guard settleTask == nil, Self.displaySet() == current,
              let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return }
        var found: [CGWindowID: (pid: pid_t, frame: CGRect)] = [:]
        for window in list where window[kCGWindowLayer as String] as? Int == 0 {
            guard let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width >= 80, frame.height >= 60 else { continue }
            found[id] = (pid, frame)
        }
        for (id, entry) in waiting where found[id] != nil { found[id] = entry }  // not put back yet
        saved[current] = found
    }

    private func displaysChanged() {
        snapshotTask?.cancel()
        settleTask?.cancel()
        // Docks bring displays up one after another.
        settleTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self else { return }
            let now = Self.displaySet()
            if now != self.current {
                self.current = now
                self.waiting = self.saved[now] ?? [:]
                self.restoreWaiting()
            }
            self.settleTask = nil
            self.snapshotSoon()
        }
    }

    private func restoreWaiting() {
        guard AXIsProcessTrusted() else { return }
        for pid in Set(waiting.values.map(\.pid)) {
            guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else {
                waiting = waiting.filter { $0.value.pid != pid }
                continue
            }
            for window in AXWindow.all(of: pid) {
                guard let id = window.id, let entry = waiting.removeValue(forKey: id) else { continue }
                if window.frame != entry.frame { window.setFrame(entry.frame) }
            }
        }
    }
}

/// The zones over a screen while a window is dragged.
private struct ZoneOverlay: View {
    let zones: [CGRect]
    let gap: Double
    let selected: Int

    var body: some View {
        GeometryReader { geo in
            ForEach(zones.indices, id: \.self) { index in
                let frame = WindowLayout.frame(zones[index], in: CGRect(origin: .zero, size: geo.size), gap: max(gap, 8))
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(index == selected ? Color.accentColor.opacity(0.35) : Color.white.opacity(0.10))
                    .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.35)) }
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
            }
        }
    }
}
