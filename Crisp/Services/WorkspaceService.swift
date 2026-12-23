import AppKit

/// Saves the open apps and the places of their windows, and brings them back. Looks at windows only when asked.
@MainActor
final class WorkspaceService: ObservableObject {
    static let shared = WorkspaceService()
    private static let key = "navaja.workspaces"

    @Published private(set) var workspaces: [Workspace] = UserDefaults.standard.data(forKey: key)
        .flatMap { try? JSONDecoder().decode([Workspace].self, from: $0) } ?? []
    /// The one being opened.
    @Published private(set) var opening: UUID?
    @Published private(set) var message: String?

    private init() {}

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(workspaces), forKey: Self.key) }

    private func change(_ id: UUID, _ edit: (inout Workspace) -> Void) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        edit(&workspaces[index])
        save()
    }

    // MARK: - The list

    func add() {
        guard let apps = appsNow() else { return }
        workspaces.append(Workspace(name: Workspace.newName(String(localized: "Workspace"), besides: workspaces.map(\.name)), apps: apps))
        save()
    }

    /// The same workspace with the windows of now.
    func update(_ id: UUID) {
        guard let apps = appsNow() else { return }
        change(id) { $0.apps = apps }
    }

    func rename(_ id: UUID, to name: String) { change(id) { $0.name = name } }
    func setHidesOthers(_ hides: Bool, _ id: UUID) { change(id) { $0.hidesOthers = hides } }

    func setShortcut(_ shortcut: KeyboardShortcut?, _ id: UUID) {
        SettingsService.shared.assignStaticShortcut(shortcut) { new in change(id) { $0.shortcut = new } }
    }

    /// Something else took the shortcut. The caller registers them all again.
    func release(_ shortcut: KeyboardShortcut) {
        for one in workspaces where one.shortcut?.sameKeys(as: shortcut) == true { change(one.id) { $0.shortcut = nil } }
    }

    func delete(_ id: UUID) {
        workspaces.removeAll { $0.id == id }
        save()
        HotkeyService.shared.syncRegistrations()
    }

    // MARK: - Saving

    private static func displays() -> [Workspace.Display] {
        // The one with the menu bar comes first.
        NSScreen.screens.compactMap { screen in
            let id = screen.displayID
            return DisplayInfo.cgDisplayUUID(id).map { Workspace.Display(id: $0, frame: CGDisplayBounds(id)) }
        }
    }

    /// Windows that can be put somewhere: not minimized, not in full screen, not panels.
    private static func windows(of pid: pid_t) -> [(window: AXWindow, frame: CGRect)] {
        AXWindow.all(of: pid).filter { $0.isStandard && !$0.isMinimized && !$0.isFullScreen }.compactMap { window in
            window.frame.map { (window, $0) }
        }
    }

    private static func others() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != getpid() }
    }

    /// Nil, with a message, when there is nothing to save.
    private func appsNow() -> [Workspace.App]? {
        message = nil
        guard AXIsProcessTrusted() else {
            Accessibility.ask()
            message = String(localized: "Allow Navaja under Privacy & Security > Accessibility, then try again.")
            return nil
        }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var order: [pid_t] = []
        for info in list where info[kCGWindowLayer as String] as? Int == 0 {
            if let pid = info[kCGWindowOwnerPID as String] as? pid_t, !order.contains(pid) { order.append(pid) }
        }
        let displays = Self.displays()
        let apps = Self.others().compactMap { app -> (Int, Workspace.App)? in
            guard !app.isHidden, let id = app.bundleIdentifier, let place = order.firstIndex(of: app.processIdentifier) else { return nil }
            let windows = Self.windows(of: app.processIdentifier).compactMap { Workspace.save($0.frame, on: displays) }
            guard !windows.isEmpty else { return nil }
            return (place, Workspace.App(bundleID: id, name: app.localizedName ?? id, windows: windows))
        }.sorted { $0.0 < $1.0 }.map(\.1)
        guard !apps.isEmpty else {
            message = String(localized: "No windows to save. Open the apps you want first.")
            return nil
        }
        return apps
    }

    // MARK: - Opening

    func open(_ id: UUID) {
        guard opening == nil, let workspace = workspaces.first(where: { $0.id == id }) else { return }
        opening = id
        message = nil
        Task {
            await bringBack(workspace)
            opening = nil
        }
    }

    private func bringBack(_ workspace: Workspace) async {
        guard AXIsProcessTrusted() else {
            Accessibility.ask()
            tell(String(localized: "Allow Navaja under Privacy & Security > Accessibility, then try again."))
            return
        }
        var missing: [String] = [], waiting: [Workspace.App] = []
        for app in workspace.apps {
            if let running = Self.running(app.bundleID) {
                if running.isHidden { running.unhide() }
                waiting.append(app)
                // Opened again, an app without a window makes one.
                if AXWindow.all(of: running.processIdentifier).isEmpty, !QuitOnCloseService.hasWindowElsewhere(running.processIdentifier) {
                    launch(app.bundleID)
                }
            } else if launch(app.bundleID) {
                waiting.append(app)
            } else {
                missing.append(app.name)
            }
        }
        let displays = Self.displays(), start = Date()
        var firstSeen: [String: Date] = [:], placed: [(AXWindow, CGRect)] = []
        // Apps open at their own pace, and some bring back their windows one by one.
        while !waiting.isEmpty, Date().timeIntervalSince(start) < 20 {
            for app in waiting {
                guard let running = Self.running(app.bundleID) else { continue }
                let windows = Self.windows(of: running.processIdentifier)
                guard !windows.isEmpty else { continue }
                let seen = firstSeen[app.bundleID] ?? Date()
                firstSeen[app.bundleID] = seen
                let settled = running.launchDate.map { $0 < start.addingTimeInterval(-10) } ?? true
                guard settled || windows.count >= app.windows.count || Date().timeIntervalSince(seen) > 3 else { continue }
                let places = app.windows.compactMap { Workspace.frame(of: $0, on: displays) }
                for (window, place) in zip(windows, Workspace.match(windows.map(\.frame), to: places)) {
                    guard let place else { continue }
                    if window.frame != places[place] { window.window.setFrame(places[place]) }
                    placed.append((window.window, places[place]))
                }
                waiting.removeAll { $0.bundleID == app.bundleID }
            }
            if !waiting.isEmpty { try? await Task.sleep(for: .seconds(0.3)) }
        }
        // An app that just opened may move its window once more.
        try? await Task.sleep(for: .seconds(0.8))
        for (window, frame) in placed where window.frame.map({ !Self.isClose($0, frame) }) == true { window.setFrame(frame) }
        if workspace.hidesOthers {
            let kept = Set(workspace.apps.map(\.bundleID))
            for app in Self.others() where !(app.bundleIdentifier.map(kept.contains) ?? false) && !app.isHidden { app.hide() }
        }
        if let front = workspace.apps.first.flatMap({ Self.running($0.bundleID) }) { AXWindow.all(of: front.processIdentifier).first?.bringForward() }
        if !missing.isEmpty { tell(String(localized: "Not installed: \(missing.joined(separator: ", "))")) }
        if !waiting.isEmpty { tell(String(localized: "No window to place: \(waiting.map(\.name).joined(separator: ", "))")) }
    }

    private static func running(_ bundleID: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }
    }

    /// False if the app is not on this Mac.
    @discardableResult
    private func launch(_ bundleID: String) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: how)
        return true
    }

    /// Terminals and others only take whole rows, so a little off is fine.
    private static func isClose(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 4 && abs(a.minY - b.minY) < 4 && abs(a.width - b.width) < 40 && abs(a.height - b.height) < 40
    }

    private func tell(_ text: String) {
        message = [message, text].compactMap { $0 }.joined(separator: "\n")
        QuickToast.show(text, symbol: "macwindow.on.rectangle", seconds: 3)
    }
}
