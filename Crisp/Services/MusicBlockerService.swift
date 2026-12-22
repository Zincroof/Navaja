import AppKit

/// Closes Music when a play key or headphones open it. It hears only that an app is opening, and
/// asks macOS how long ago the last click and key press were, so it needs no permission.
@MainActor
final class MusicBlockerService: ObservableObject {
    static let shared = MusicBlockerService()

    private enum Keys {
        static let on = "navaja.musicBlocker.enabled", always = "navaja.musicBlocker.always", player = "navaja.musicBlocker.player"
    }
    nonisolated private static let music = "com.apple.Music"

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Keys.on); update() }
    }
    /// Also when the user opens it.
    @Published var always = UserDefaults.standard.bool(forKey: Keys.always) {
        didSet { UserDefaults.standard.set(always, forKey: Keys.always) }
    }
    /// Bundle id of the app to open instead.
    @Published var player = UserDefaults.standard.string(forKey: Keys.player) {
        didSet { UserDefaults.standard.set(player, forKey: Keys.player) }
    }

    private var tokens: [NSObjectProtocol] = []
    private var blocked: pid_t = 0
    private var allowed: pid_t = 0

    private init() {}
    func start() { update() }

    private func update() {
        let center = NSWorkspace.shared.notificationCenter
        tokens.forEach(center.removeObserver)
        tokens = []
        guard isEnabled else { return }
        for name in [NSWorkspace.willLaunchApplicationNotification, NSWorkspace.didLaunchApplicationNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let app, app.bundleIdentifier == Self.music else { return }
                let pid = app.processIdentifier
                MainActor.assumeIsolated { Self.shared.opened(pid) }
            })
        }
    }

    private func opened(_ pid: pid_t) {
        // Told twice for each launch: the first answer stands.
        guard pid != allowed, let app = NSRunningApplication(processIdentifier: pid) else { return }
        if pid == blocked { app.forceTerminate(); return }
        func since(_ type: CGEventType) -> Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type) }
        let click = min(since(.leftMouseDown), since(.leftMouseUp), since(.rightMouseUp))
        let media = CGEventType(rawValue: 14).map(since) ?? .infinity  // NSEvent.EventType.systemDefined
        guard always || TweaksCore.openedByItself(sinceClick: click, sinceKey: since(.keyDown), sinceMediaKey: media) else {
            allowed = pid
            return
        }
        blocked = pid
        app.forceTerminate()  // it has only begun to open, so there is nothing to save
        guard let player, player != Self.music, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}
