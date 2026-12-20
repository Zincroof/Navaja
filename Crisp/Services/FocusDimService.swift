import AppKit

/// Fades everything behind the window in use: one black, click-through window per screen,
/// ordered right below the front window. Nothing runs until the front window changes.
@MainActor
final class FocusDimService: ObservableObject {
    static let shared = FocusDimService()

    @Published var isEnabled = UserDefaults.standard.bool(forKey: "crisp.focusDim") {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "crisp.focusDim")
            update()
        }
    }
    /// 0.1...0.9, the share of light taken away.
    @Published var strength = UserDefaults.standard.object(forKey: "crisp.focusDimStrength") as? Double ?? 0.4 {
        didSet {
            UserDefaults.standard.set(strength, forKey: "crisp.focusDimStrength")
            if isEnabled { dim() }
        }
    }
    @Published var otherDisplays = UserDefaults.standard.object(forKey: "crisp.focusDimOthers") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(otherDisplays, forKey: "crisp.focusDimOthers")
            if isEnabled { dim() }
        }
    }

    private var overlays: [CGDirectDisplayID: NSWindow] = [:]
    private var pending: Task<Void, Never>?
    private var screenToken: NSObjectProtocol?

    private init() {}

    func start() { if isEnabled { update() } }

    private func update() {
        guard isEnabled else {
            FrontWindowObserver.shared.listen("focusDim", nil)
            pending?.cancel()
            if let screenToken { NotificationCenter.default.removeObserver(screenToken) }
            screenToken = nil
            fade(Array(overlays.keys))
            return
        }
        FrontWindowObserver.shared.listen("focusDim") { [weak self] change in
            if change == .front { self?.dimSoon() }
        }
        if screenToken == nil {
            screenToken = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.dimSoon() } }
        }
        dim()
    }

    /// The window server settles the new order just after the notification.
    private func dimSoon() {
        dim()
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            if !Task.isCancelled { self?.dim() }
        }
    }

    private func dim() {
        guard isEnabled else { return }
        guard let front = Self.frontWindow() else { return fade(Array(overlays.keys)) }
        let height = NSScreen.screens.first?.frame.height ?? 0
        let frame = WindowLayout.flipped(front.frame, primaryHeight: height)
        let home = NSScreen.screens.max {
            $0.frame.intersection(frame).area < $1.frame.intersection(frame).area
        }
        var live: Set<CGDirectDisplayID> = []
        for screen in NSScreen.screens where otherDisplays || screen == home {
            live.insert(screen.displayID)
            let window = overlays[screen.displayID] ?? Self.makeOverlay()
            overlays[screen.displayID] = window
            if window.frame != screen.frame { window.setFrame(screen.frame, display: true) }
            window.order(.below, relativeTo: front.id)
            if abs(window.alphaValue - strength) > 0.001 {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    window.animator().alphaValue = strength
                }
            }
        }
        fade(overlays.keys.filter { !live.contains($0) })
    }

    private func fade(_ ids: [CGDirectDisplayID]) {
        for id in ids {
            guard let window = overlays.removeValue(forKey: id) else { continue }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                window.animator().alphaValue = 0
            }, completionHandler: { MainActor.assumeIsolated { window.close() } })
        }
    }

    /// The front app's topmost ordinary window. nil on an empty desktop: nothing to point at.
    private static func frontWindow() -> (id: Int, frame: CGRect)? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return nil }
        for window in list where window[kCGWindowOwnerPID as String] as? pid_t == pid
            && window[kCGWindowLayer as String] as? Int == 0 {
            guard let id = window[kCGWindowNumber as String] as? Int, !shared.overlays.values.contains(where: { $0.windowNumber == id }),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 60, frame.height > 60 else { continue }
            return (id, frame)
        }
        return nil
    }

    private static func makeOverlay() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.alphaValue = 0
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.animationBehavior = .none
        window.sharingType = .none  // not in screenshots
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        return window
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
