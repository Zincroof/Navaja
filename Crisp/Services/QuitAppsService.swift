import AppKit

/// The open apps, to quit several at once. Looks at them only while its window is open.
@MainActor
final class QuitAppsService: ObservableObject {
    static let shared = QuitAppsService()
    private init() {}

    struct App: Identifiable {
        let running: NSRunningApplication
        let name: String
        var id: pid_t { running.processIdentifier }
    }

    @Published private(set) var apps: [App] = []
    @Published var chosen: Set<pid_t> = []
    /// Asked to quit a moment ago.
    @Published private(set) var quitting: Set<pid_t> = []
    /// Asked to quit, and still open after a few seconds.
    @Published private(set) var stillOpen: Set<pid_t> = []

    private var tokens: [NSObjectProtocol] = []

    func open() {
        guard tokens.isEmpty else { return }
        chosen = []; quitting = []; stillOpen = []
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            tokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                let isGone = note.name == NSWorkspace.didTerminateApplicationNotification
                MainActor.assumeIsolated { self?.refresh(without: isGone ? pid : nil) }
            })
        }
        refresh()
    }

    func close() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        apps = []; chosen = []; quitting = []; stillOpen = []
    }

    /// Asks each to quit itself, as its own Quit does, so it can still offer to save.
    func quitChosen() {
        let asked = chosen
        chosen = []
        stillOpen.subtract(asked)
        for app in apps where asked.contains(app.id) {
            if app.running.terminate() { quitting.insert(app.id) } else { stillOpen.insert(app.id) }
        }
        Task {
            try? await Task.sleep(for: .seconds(5))
            stillOpen.formUnion(asked.intersection(quitting))
            quitting.subtract(asked)
        }
    }

    /// `gone`: just quit, but may still be listed.
    private func refresh(without gone: pid_t? = nil) {
        apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != gone
                && $0.processIdentifier != getpid() && $0.bundleIdentifier != "com.apple.finder" }
            .map { App(running: $0, name: $0.localizedName ?? $0.bundleURL?.deletingPathExtension().lastPathComponent ?? "") }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let open = Set(apps.map(\.id))
        chosen.formIntersection(open); quitting.formIntersection(open); stillOpen.formIntersection(open)
    }
}
