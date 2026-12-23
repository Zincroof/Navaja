import AppKit

/// Focus Follows Mouse: the window the pointer rests on comes forward. Hears the pointer move only while on.
@MainActor
final class FocusFollowsService: ObservableObject {
    static let shared = FocusFollowsService()
    static let delays = 0.1...1.0

    private enum Keys {
        static let on = "navaja.focusFollows.enabled", delay = "navaja.focusFollows.delay", skipped = "navaja.focusFollows.skipped"
    }

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            guard isEnabled != oldValue else { return }
            if isEnabled, !AXIsProcessTrusted() { Accessibility.ask() }
            update()
        }
    }
    @Published var delay = (UserDefaults.standard.object(forKey: Keys.delay) as? Double).map { min(delays.upperBound, max(delays.lowerBound, $0)) } ?? 0.3 {
        didSet { UserDefaults.standard.set(delay, forKey: Keys.delay) }
    }
    @Published var skippedApps = UserDefaults.standard.stringArray(forKey: Keys.skipped) ?? [] {
        didSet { UserDefaults.standard.set(skippedApps, forKey: Keys.skipped) }
    }
    @Published private(set) var needsAccess = false

    private var monitor: Any?
    private var waiting: Task<Void, Never>?
    private var lastMove = 0.0
    /// Where the pointer rested last. The same window is not brought forward again, so ⌘Tab keeps its choice.
    private var lastWindow: CGWindowID?

    private init() {}

    func update() {
        needsAccess = isEnabled && !AXIsProcessTrusted()
        if isEnabled, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
                MainActor.assumeIsolated { FocusFollowsService.shared.moved() }
            }
        } else if !isEnabled, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            waiting?.cancel()
            waiting = nil
            lastWindow = nil
        }
    }

    private func moved() {
        lastMove = ProcessInfo.processInfo.systemUptime
        guard waiting == nil else { return }
        waiting = Task {
            while !Task.isCancelled {
                let left = lastMove + delay - ProcessInfo.processInfo.systemUptime
                if left <= 0 { break }
                try? await Task.sleep(for: .seconds(left))
            }
            guard !Task.isCancelled else { return }
            waiting = nil
            rested()
        }
    }

    private func rested() {
        let trusted = AXIsProcessTrusted()
        if needsAccess == trusted { needsAccess = !trusted }
        guard trusted, NSEvent.pressedMouseButtons == 0,
              NSEvent.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
              let point = CGEvent(source: nil)?.location else { return }
        var display = CGMainDisplayID(), count: UInt32 = 0
        _ = CGGetDisplaysWithPoint(point, 1, &display, &count)
        let target = FocusFollowsCore.target(at: point, in: Self.windows(), own: getpid(), screen: CGDisplayBounds(display))
        guard target?.id != lastWindow else { return }
        lastWindow = target?.id
        guard let target, let app = NSRunningApplication(processIdentifier: target.pid), app.activationPolicy == .regular,
              app.bundleIdentifier.map(skippedApps.contains) != true,
              AXWindow.focused?.id != target.id,
              // Over the Dock, for one, this is another app.
              AXWindow.owner(at: point) == target.pid else { return }
        AXWindow.all(of: target.pid).first { $0.id == target.id }?.bringForward()
    }

    /// The app whose window is under a point. Nil over a menu, the menu bar or Navaja itself.
    static func app(at point: CGPoint) -> String? {
        var display = CGMainDisplayID(), count: UInt32 = 0
        _ = CGGetDisplaysWithPoint(point, 1, &display, &count)
        return FocusFollowsCore.target(at: point, in: windows(), own: getpid(), screen: CGDisplayBounds(display))
            .flatMap { NSRunningApplication(processIdentifier: $0.pid)?.bundleIdentifier }
    }

    private static func windows() -> [FocusFollowsCore.Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard (info[kCGWindowAlpha as String] as? Double ?? 1) > 0, let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, let layer = info[kCGWindowLayer as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return .init(id: id, pid: pid, layer: layer, frame: frame)
        }
    }
}
