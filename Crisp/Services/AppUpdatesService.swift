import AppKit

/// App Updates: goes online only with Check for Updates, and downloads the same public list for everyone.
/// Only App Store apps and apps with a list of their own are asked about by name, from Apple and from their maker.
@MainActor
final class AppUpdatesService: ObservableObject {
    static let shared = AppUpdatesService()
    private static let ignoredKey = "navaja.appUpdates.ignoredApps"

    struct Row: Identifiable, Equatable {
        let app: AppUpdates.App
        let latest: AppUpdates.Latest?
        /// Nil if it could not be found or compared.
        let isOutdated: Bool?
        var id: String { app.id }
    }

    @Published private(set) var rows: [Row] = []
    @Published private(set) var isChecking = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var message: String?
    @Published var ignoredApps = UserDefaults.standard.stringArray(forKey: ignoredKey) ?? [] {
        didSet { UserDefaults.standard.set(ignoredApps, forKey: Self.ignoredKey) }
    }
    private var found: [String: AppUpdates.Latest] = [:]

    private init() {}

    var updates: [Row] { rows.filter { $0.isOutdated == true && !ignoredApps.contains($0.app.bundleID) } }

    func check() {
        guard !isChecking, OnlineNotice.appUpdates.accept() else { return }
        isChecking = true
        message = nil
        Task {
            let result = await Self.find()
            if let result {
                found = result
                lastCheck = Date()
                await compare()
            } else {
                message = String(localized: "Could not get the list. Check your internet connection. If you use a firewall, allow Navaja and try again.")
            }
            isChecking = false
        }
    }

    /// Reads the versions here again, without going online.
    func compare() async {
        guard lastCheck != nil else { return }
        let apps = await Task.detached { Self.installed() }.value
        rows = apps.map { app in Row(app: app, latest: found[app.path], isOutdated: found[app.path].flatMap { AppUpdates.isNewer($0.version, than: app) }) }
    }

    nonisolated static func installed() -> [AppUpdates.App] {
        let files = FileManager.default, own = Bundle.main.bundleIdentifier
        func list(_ folder: String) -> [String] { ((try? files.contentsOfDirectory(atPath: folder)) ?? []).filter { !$0.hasPrefix(".") }.map { folder + "/" + $0 } }
        let top = list("/Applications") + list(NSHomeDirectory() + "/Applications")
        // Setapp updates its own apps.
        let inside = top.filter { !$0.hasSuffix(".app") && !$0.hasSuffix("/Setapp") }.flatMap(list)
        return (top + inside).filter { $0.hasSuffix(".app") }.compactMap { path -> AppUpdates.App? in
            guard let data = files.contents(atPath: path + "/Contents/Info.plist"),
                  let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
                  let id = info["CFBundleIdentifier"] as? String, !id.hasPrefix("com.apple."), id != own else { return nil }
            return AppUpdates.App(path: path, bundleID: id, version: info["CFBundleShortVersionString"] as? String, build: info["CFBundleVersion"] as? String,
                                  isFromStore: files.fileExists(atPath: path + "/Contents/_MASReceipt/receipt"), feed: AppUpdates.web(info["SUFeedURL"] as? String))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private nonisolated static func find() async -> [String: AppUpdates.Latest]? {
        let apps = installed(), store = apps.filter(\.isFromStore), others = apps.filter { !$0.isFromStore }
        let version = ProcessInfo.processInfo.operatingSystemVersion, system = [version.majorVersion, version.minorVersion, version.patchVersion]
        #if arch(arm64)
        let tag = AppUpdates.tag(system: system[0], isArm: true)
        #else
        let tag = AppUpdates.tag(system: system[0], isArm: false)
        #endif
        let setup = URLSessionConfiguration.ephemeral
        // Time to answer a firewall that asks about Navaja.
        setup.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: setup)
        defer { session.finishTasksAndInvalidate() }
        func get(_ url: URL?) async -> Data? {
            guard let url, let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return data
        }
        async let homebrew = get(URL(string: "https://formulae.brew.sh/api/cask.json"))
        async let apple = store.isEmpty ? nil : get(AppUpdates.storeURL(store.map(\.bundleID), country: Locale.current.region?.identifier ?? "US"))
        guard let list = await homebrew else { return nil }
        let owned = BrewService.caskroom.map { Set((try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? []) } ?? []
        var found = autoreleasepool { AppUpdates.matches(list, for: others, owned: owned, system: system, tag: tag) }
        if let answer = await apple {
            let latest = AppUpdates.store(answer, system: system)
            for app in store { found[app.path] = latest[app.bundleID] }
        }
        // Only the ones the list does not have.
        await withTaskGroup(of: (String, AppUpdates.Latest?).self) { group in
            for app in others where found[app.path] == nil {
                guard let feed = app.feed else { continue }
                group.addTask { (app.path, await get(feed).flatMap { AppUpdates.feed($0, system: system) }) }
            }
            for await (path, latest) in group { found[path] = latest }
        }
        return found
    }

    /// What Homebrew calls it, if Homebrew installed it here.
    static func homebrewToken(_ row: Row) -> String? {
        guard case .homebrew(let token)? = row.latest?.source, let room = BrewService.caskroom,
              FileManager.default.fileExists(atPath: "\(room)/\(token)") else { return nil }
        return token
    }

    func openStore(_ row: Row) {
        guard let page = row.latest?.website, var address = URLComponents(url: page, resolvingAgainstBaseURL: false), address.host == "apps.apple.com" else { return }
        address.scheme = "macappstore"
        if let url = address.url { NSWorkspace.shared.open(url) }
    }
}
