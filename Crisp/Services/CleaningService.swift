import AppKit

/// Finds old files that are safe to remove, when asked or on a schedule. Everything goes to the Trash.
/// Off, it does nothing. On, it waits for the next date and does nothing until then.
@MainActor
final class CleaningService: ObservableObject {
    static let shared = CleaningService()

    struct Item: Identifiable, Sendable, Equatable {
        let url: URL
        let kind: CleaningPlan.Kind
        let bytes: Int64
        let date: Date
        /// The chat app that saved it.
        var app: String?
        var id: String { url.path }
    }

    @Published var plan: CleaningPlan { didSet { if plan != oldValue { save(); schedule() } } }
    @Published private(set) var items: [Item] = []
    @Published private(set) var isBusy = false
    @Published private(set) var message: String?

    private var timer: Timer?
    private var wake: NSObjectProtocol?

    private init() {
        plan = UserDefaults.standard.data(forKey: CleaningPlan.key).flatMap { try? JSONDecoder().decode(CleaningPlan.self, from: $0) }?.checked ?? CleaningPlan()
        schedule()
    }

    static func startIfEnabled() { if UserDefaults.standard.data(forKey: CleaningPlan.key) != nil { _ = shared } }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(plan), forKey: CleaningPlan.key) }

    // MARK: Schedule

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard let next = plan.next(now: Date()) else {
            if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
            wake = nil
            return
        }
        if wake == nil {
            // A timer stands still while the Mac sleeps.
            wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schedule() }
            }
        }
        wait(until: max(next, Date().addingTimeInterval(60)))
    }

    private func wait(until date: Date) {
        timer?.invalidate()
        let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.runNow() } }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func runNow() {
        // Not during a call or a film, and not while nobody is there to see the list.
        guard !isBusy, SystemAlertsService.canTell else { return wait(until: Date().addingTimeInterval(600)) }
        Task {
            await find(plan.kinds, days: plan.days)
            plan.lastRun = Date()
            guard !items.isEmpty else { return }
            if plan.asksFirst {
                ToolWindow.shared.open("scheduled-cleaning")
            } else {
                await moveToTrash(items)
                if let message { QuickToast.show(message, symbol: "trash", seconds: 5) }
            }
        }
    }

    // MARK: Find and move

    func find(_ kinds: Set<CleaningPlan.Kind>, days: Int) async {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        // An app that is open can still need its files.
        let open = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
        items = await Task.detached(priority: .utility) { Self.search(kinds, before: Date().addingTimeInterval(-Double(max(days, 0)) * 86400), open: open) }.value
        isBusy = false
    }

    func clear() {
        guard !isBusy else { return }
        items = []
        message = nil
    }

    func moveToTrash(_ list: [Item]) async {
        guard !isBusy, !list.isEmpty else { return }
        isBusy = true
        let moved = await Task.detached(priority: .utility) {
            list.filter { item in CleaningPlan.mayMove(item.url, from: Self.folders(item.kind)) && (try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)) != nil }
        }.value
        let gone = Set(moved.map(\.id)), size = moved.reduce(0) { $0 + $1.bytes }.formatted(.byteCount(style: .file, spellsOutZero: false))
        items.removeAll { gone.contains($0.id) }
        let left = list.count - moved.count
        message = left == 0 ? String(localized: "Moved \(moved.count) items (\(size)) to the Trash.") : String(localized: "Moved \(moved.count) items (\(size)) to the Trash. \(left) could not be moved.")
        isBusy = false
    }

    // MARK: Reading the disk

    private nonisolated static func folders(_ kind: CleaningPlan.Kind) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = switch kind {
        case .installers: ["Downloads", "Desktop"]
        case .chatFiles: ["Downloads", "Downloads/Telegram Desktop"]
        case .caches: ["Library/Caches"]
        case .logs: ["Library/Logs"]
        case .builds: ["Library/Developer/Xcode/DerivedData"]
        }
        return paths.map { home.appendingPathComponent($0, isDirectory: true) }
    }

    private nonisolated static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey, .contentModificationDateKey, .addedToDirectoryDateKey]

    private nonisolated static func search(_ kinds: Set<CleaningPlan.Kind>, before limit: Date, open: Set<String>) -> [Item] {
        var found: [Item] = [], seen: Set<String> = []
        for kind in CleaningPlan.Kind.allCases where kinds.contains(kind) {
            for folder in folders(kind) {
                for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? [] {
                    guard let values = try? url.resourceValues(forKeys: keys), values.isSymbolicLink != true, !seen.contains(url.path),
                          let item = item(url, kind, values, open), item.date < limit, item.bytes > 0 else { continue }
                    seen.insert(url.path)
                    found.append(item)
                }
            }
        }
        return found.sorted { $0.bytes > $1.bytes }
    }

    private nonisolated static func item(_ url: URL, _ kind: CleaningPlan.Kind, _ values: URLResourceValues, _ open: Set<String>) -> Item? {
        let name = url.lastPathComponent, isFolder = values.isDirectory == true
        switch kind {
        case .installers, .chatFiles:
            guard !isFolder else { return nil }
            var app: String?
            if kind == .installers {
                guard InstallerSweeperService.installerExtensions.contains(url.pathExtension.lowercased()) else { return nil }
            } else {
                app = quarantine(url).flatMap(ChatFiles.savedBy).flatMap(ChatFiles.app(savedBy:)) ?? ChatFiles.app(file: name, folder: url.deletingLastPathComponent().lastPathComponent)
                guard app != nil else { return nil }
            }
            // When it came here, or when it was last changed if that is later.
            let date = [values.addedToDirectoryDate, values.contentModificationDate].compactMap { $0 }.max()
            return date.map { Item(url: url, kind: kind, bytes: Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0), date: $0, app: app) }
        case .caches, .logs, .builds:
            let id = name.lowercased()
            // macOS keeps some of these for itself, and Homebrew has its own cleanup.
            guard !id.hasPrefix("com.apple."), !["homebrew", "diagnosticreports", "cloudkit", "familycircle"].contains(id), id != Bundle.main.bundleIdentifier?.lowercased(),
                  !open.contains(where: { id == $0 || id.hasPrefix($0 + ".") }) else { return nil }
            let (bytes, newest) = isFolder ? inside(url) : (Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0), values.contentModificationDate)
            return (newest ?? values.contentModificationDate).map { Item(url: url, kind: kind, bytes: bytes, date: $0) }
        }
    }

    /// The size of a folder, and when something in it last changed.
    private nonisolated static func inside(_ folder: URL) -> (Int64, Date?) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .contentModificationDateKey]
        guard let list = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return (0, nil) }
        var bytes: Int64 = 0, newest: Date?
        for case let file as URL in list {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            bytes += Int64(values.totalFileAllocatedSize ?? 0)
            if let date = values.contentModificationDate, date > newest ?? .distantPast { newest = date }
        }
        return (bytes, newest)
    }

    private nonisolated static func quarantine(_ url: URL) -> String? {
        var text = [UInt8](repeating: 0, count: 1024)
        let count = getxattr(url.path, "com.apple.quarantine", &text, text.count, 0, XATTR_NOFOLLOW)
        return count > 0 ? String(decoding: text.prefix(count), as: UTF8.self) : nil
    }
}
