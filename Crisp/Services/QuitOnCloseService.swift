import AppKit

/// Quits an app when its last window closes. macOS tells when a window goes away, so nothing is polled.
@MainActor
final class QuitOnCloseService: ObservableObject {
    static let shared = QuitOnCloseService()

    private enum Keys { static let on = "navaja.quitOnClose.enabled", keep = "navaja.quitOnClose.keep" }
    /// Apps that are useful without a window: players, mail and chat.
    static let usuallyKept = ["com.apple.Music", "com.apple.podcasts", "com.spotify.client", "com.apple.mail", "com.apple.MobileSMS",
                              "com.apple.FaceTime", "com.apple.iCal", "com.microsoft.Outlook", "com.microsoft.teams2", "us.zoom.xos",
                              "com.tinyspeck.slackmacgap", "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram", "com.hnc.Discord",
                              "com.docker.docker", "com.parallels.desktop.console"]

    @Published var isEnabled = UserDefaults.standard.bool(forKey: Keys.on) {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.on)
            if isEnabled, !oldValue, !AXIsProcessTrusted() { Accessibility.ask() }
            update()
        }
    }
    @Published var keptApps = UserDefaults.standard.stringArray(forKey: Keys.keep) ?? usuallyKept {
        didSet { UserDefaults.standard.set(keptApps, forKey: Keys.keep) }
    }
    @Published private(set) var needsAccess = false

    private var observers: [pid_t: AXObserver] = [:]
    private var tokens: [NSObjectProtocol] = []

    private init() {}

    func update() {
        let trusted = AXIsProcessTrusted()
        needsAccess = isEnabled && !trusted
        guard isEnabled, trusted else { return stop() }
        guard tokens.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: NSNotification.Name, _ action: @escaping @MainActor (pid_t?) -> Void) {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { note in
                let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                MainActor.assumeIsolated { action(pid) }
            })
        }
        on(NSWorkspace.didLaunchApplicationNotification) { [weak self] in if let pid = $0 { self?.follow(pid) } }
        // Some apps cannot be followed until they have finished opening.
        on(NSWorkspace.didActivateApplicationNotification) { [weak self] in if let pid = $0 { self?.follow(pid) } }
        on(NSWorkspace.didTerminateApplicationNotification) { [weak self] in if let pid = $0 { self?.forget(pid) } }
        // Windows on another Space are only listed once that Space is shown.
        on(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in self?.followAll() }
        followAll()
    }

    private func stop() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        observers.keys.forEach(forget)
    }

    private func followAll() {
        NSWorkspace.shared.runningApplications.forEach { follow($0.processIdentifier) }
    }

    private func forget(_ pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func follow(_ pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
              pid != getpid(), app.bundleIdentifier != "com.apple.finder" else { return }
        if observers[pid] == nil {
            var created: AXObserver?
            guard AXObserverCreate(pid, { _, element, name, context in
                let pid = pid_t(Int(bitPattern: context)), closed = name as String == kAXUIElementDestroyedNotification
                nonisolated(unsafe) let element = element
                MainActor.assumeIsolated {
                    if closed { QuitOnCloseService.shared.windowClosed(pid) } else { QuitOnCloseService.shared.watch(AXWindow(element: element), of: pid) }
                }
            }, &created) == .success, let created,
                  AXObserverAddNotification(created, AXUIElementCreateApplication(pid), kAXWindowCreatedNotification as CFString,
                                            UnsafeMutableRawPointer(bitPattern: Int(pid))) == .success else { return }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
            observers[pid] = created
        }
        AXWindow.all(of: pid).forEach { watch($0, of: pid) }
    }

    private func watch(_ window: AXWindow, of pid: pid_t) {
        guard let observer = observers[pid], window.isStandard else { return }
        AXObserverAddNotification(observer, window.element, kAXUIElementDestroyedNotification as CFString, UnsafeMutableRawPointer(bitPattern: Int(pid)))
    }

    private func windowClosed(_ pid: pid_t) {
        Task {
            // An app that swaps one window for another needs a moment to show the new one.
            try? await Task.sleep(for: .seconds(1))
            guard isEnabled, let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated, !app.isHidden,
                  let id = app.bundleIdentifier, !keptApps.contains(id),
                  AXWindow.all(of: pid).isEmpty, !Self.hasWindowElsewhere(pid) else { return }
            app.terminate()  // its own Quit, so it can still offer to save
        }
    }

    // MARK: - Other Spaces

    private typealias Connection = @convention(c) () -> Int32
    private typealias SpacesOf = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: T.self) }
    }

    /// Accessibility leaves out windows on other Spaces. Private calls tell them from the hidden windows
    /// apps keep around; without those calls any hidden window counts, so an app may stay but never quits wrongly.
    private static func hasWindowElsewhere(_ pid: pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let ids = list.compactMap { info -> CGWindowID? in
            guard info[kCGWindowOwnerPID as String] as? pid_t == pid, info[kCGWindowLayer as String] as? Int == 0 else { return nil }
            return info[kCGWindowNumber as String] as? CGWindowID
        }
        guard !ids.isEmpty else { return false }
        guard let connection = symbol("CGSMainConnectionID", as: Connection.self), let spacesOf = symbol("CGSCopySpacesForWindows", as: SpacesOf.self) else { return true }
        return ids.contains { id in
            guard let spaces = spacesOf(connection(), 7, [id] as CFArray)?.takeRetainedValue() else { return false }
            return CFArrayGetCount(spaces) > 0
        }
    }
}
