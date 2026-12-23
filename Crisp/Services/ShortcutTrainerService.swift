import AppKit

/// Shortcut Trainer: click a menu item, and its keyboard shortcut shows for a moment.
/// Follows only the app in front, and only while on. Nothing is saved.
@MainActor
final class ShortcutTrainerService: ObservableObject {
    static let shared = ShortcutTrainerService()
    private static let key = "navaja.shortcutTrainer.enabled"

    @Published var isEnabled = UserDefaults.standard.bool(forKey: key) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.key)
            guard isEnabled != oldValue else { return }
            if isEnabled, !AXIsProcessTrusted() { Accessibility.ask() }
            update()
        }
    }
    @Published private(set) var needsAccess = false

    private var observer: AXObserver?
    private var pid: pid_t = 0
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var later: Task<Void, Never>?

    private init() {}

    /// At start, after a change, and when the access is given or taken away.
    func update() {
        let trusted = AXIsProcessTrusted()
        if needsAccess != (isEnabled && !trusted) { needsAccess = isEnabled && !trusted }
        if isEnabled, tokens.isEmpty {
            let workspace = NSWorkspace.shared.notificationCenter, access = DistributedNotificationCenter.default()
            tokens = [
                (workspace, workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { ShortcutTrainerService.shared.follow() }
                }),
                (access, access.addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { ShortcutTrainerService.shared.updateSoon() }
                })
            ]
        } else if !isEnabled {
            for (center, token) in tokens { center.removeObserver(token) }
            tokens = []
            later?.cancel()
        }
        if isEnabled, trusted { follow() } else { leave() }
    }

    /// The access takes a moment to show.
    private func updateSoon() {
        later?.cancel()
        later = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { update() }
        }
    }

    private func follow() {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(), AXIsProcessTrusted() else { return leave() }
        guard app.processIdentifier != pid else { return }
        leave()
        var created: AXObserver?
        guard AXObserverCreate(app.processIdentifier, { _, element, _, _ in
            nonisolated(unsafe) let element = element
            MainActor.assumeIsolated { ShortcutTrainerService.shared.chosen(element) }
        }, &created) == .success, let created,
              AXObserverAddNotification(created, AXUIElementCreateApplication(app.processIdentifier),
                                        kAXMenuItemSelectedNotification as CFString, nil) == .success else {
            // An app that is still opening: once more in a moment.
            if app.launchDate.map({ -$0.timeIntervalSinceNow < 10 }) == true { updateSoon() }
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        pid = app.processIdentifier
    }

    private func leave() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        pid = 0
    }

    private func chosen(_ item: AXUIElement) {
        func since(_ type: CGEventType) -> Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type) }
        guard MenuShortcut.isClicked(sinceClick: min(since(.leftMouseUp), since(.rightMouseUp)), sinceKey: since(.keyDown)) else { return }
        // A busy app must not hold up this one.
        AXUIElementSetMessagingTimeout(item, 0.25)
        guard let title = item.menuText(kAXTitleAttribute), !title.isEmpty, let keys = item.menuShortcut else { return }
        QuickToast.show("\(keys)   \(title)", symbol: "keyboard", seconds: 2.2)
    }
}

extension AXUIElement {
    private func menuValue(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }

    func menuText(_ name: String) -> String? { menuValue(name) as? String }

    /// What a menu item shows on its right.
    var menuShortcut: String? {
        MenuShortcut.text(character: menuText("AXMenuItemCmdChar"), keyCode: (menuValue("AXMenuItemCmdVirtualKey") as? NSNumber)?.intValue,
                          modifiers: (menuValue("AXMenuItemCmdModifiers") as? NSNumber)?.intValue ?? 0)
    }
}
