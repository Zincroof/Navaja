import AppKit

/// Homebrew: the packages it has, and its own commands to change them. Runs only what a button asks for.
@MainActor
final class BrewService: ObservableObject {
    static let shared = BrewService()

    @Published private(set) var packages: [BrewList.Package] = []
    @Published private(set) var found: [BrewList.Package] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isSearching = false
    /// What runs now, such as "Installing wget".
    @Published private(set) var job: String?
    @Published private(set) var log = ""
    @Published private(set) var message: String?
    /// The command to finish in Terminal, when it needs the Mac's password.
    @Published private(set) var forTerminal: [String]?

    private var running: Process?
    private var search: Task<Void, Never>?

    private init() {}

    static var brew: URL? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }.map(URL.init(fileURLWithPath:))
    }

    /// Where it notes the apps it installed.
    nonisolated static var caskroom: String? {
        ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"].first { FileManager.default.fileExists(atPath: $0) }
    }

    private static var hasList: Bool {
        !((try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/Library/Caches/Homebrew/api")) ?? []).isEmpty
    }

    // MARK: Reading

    func load() async {
        guard let brew = Self.brew, !isLoading else { return }
        // Without its list Homebrew would download one now, unasked.
        guard OnlineNotice.homebrew.isAccepted || Self.hasList else {
            message = String(localized: "Homebrew has no list of packages yet. Click Updates, then Check Now.")
            return
        }
        isLoading = true
        defer { isLoading = false }
        async let info = Self.read(brew, ["info", "--json=v2", "--installed"])
        async let outdated = Self.read(brew, ["outdated", "--json=v2"])
        let (all, old) = await (info, outdated)
        guard let list = try? BrewList.packages(all) else {
            message = String(localized: "Homebrew did not give its list. Try brew doctor in Terminal.")
            return
        }
        packages = (try? BrewList.mark(list, outdated: old)) ?? list
        // The search results show what is installed too.
        found = found.map { one in packages.first { $0.id == one.id } ?? { var one = one; one.installed = nil; one.isOutdated = false; return one }() }
    }

    func look(for text: String) {
        search?.cancel()
        let query = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard let brew = Self.brew, OnlineNotice.homebrew.isAccepted, query.count > 1, BrewList.isToken(query) else {
            found = []
            isSearching = false
            return
        }
        isSearching = true
        search = Task {
            try? await Task.sleep(for: .seconds(0.4))  // while still typing
            guard !Task.isCancelled else { return }
            async let apps = Self.names(brew, "--cask", query)
            async let tools = Self.names(brew, "--formula", query)
            let list = await BrewList.sorted(apps + tools)
            guard !Task.isCancelled else { return }
            let installed = Dictionary(packages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // An exact name first.
            found = list.map { installed[$0.id] ?? $0 }.sorted { ($0.token == query ? 0 : 1) < ($1.token == query ? 0 : 1) }
            isSearching = false
        }
    }

    private nonisolated static func names(_ brew: URL, _ kind: String, _ query: String) async -> [BrewList.Package] {
        let text = String(decoding: await read(brew, ["search", kind, query]), as: UTF8.self), names = BrewList.found(text, for: query)
        guard !names.isEmpty else { return [] }
        return (try? BrewList.packages(await read(brew, ["info", "--json=v2", kind] + names))) ?? []
    }

    private nonisolated static func environment() -> [String: String] {
        let own = ProcessInfo.processInfo.environment
        var new = ["HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_ANALYTICS": "1", "HOMEBREW_NO_ENV_HINTS": "1", "HOMEBREW_NO_COLOR": "1",
                   "HOMEBREW_NO_EMOJI": "1", "HOMEBREW_NO_ASK": "1", "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG"] { new[key] = own[key] }
        return new
    }

    private nonisolated static func read(_ brew: URL, _ arguments: [String]) async -> Data {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process(), pipe = Pipe()
                process.executableURL = brew
                process.arguments = arguments
                process.environment = environment()
                process.standardInput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                process.standardOutput = pipe
                guard (try? process.run()) != nil else { return done.resume(returning: Data()) }
                let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
                process.waitUntilExit()
                done.resume(returning: data)
            }
        }
    }

    // MARK: Changing

    func install(_ one: BrewList.Package) { start(String(localized: "Installing \(one.name)"), ["install", kind(one), one.token], isOnline: true) }
    func remove(_ one: BrewList.Package) { start(String(localized: "Removing \(one.name)"), ["uninstall", kind(one), one.token]) }
    func update(_ one: BrewList.Package) { start(String(localized: "Updating \(one.name)"), ["upgrade", kind(one), one.token], isOnline: true) }
    func pin(_ one: BrewList.Package) {
        start(one.isPinned ? String(localized: "Allowing updates for \(one.name)") : String(localized: "Keeping \(one.name) at this version"), [one.isPinned ? "unpin" : "pin", kind(one), one.token])
    }
    func updateAll() { start(String(localized: "Updating all packages"), ["upgrade"], isOnline: true) }
    /// Gets the newest list from Homebrew.
    func check() { start(String(localized: "Checking for updates"), ["update"], isOnline: true) }

    private func kind(_ one: BrewList.Package) -> String { one.isApp ? "--cask" : "--formula" }

    private func start(_ title: String, _ arguments: [String], isOnline: Bool = false) {
        guard job == nil, !isOnline || OnlineNotice.homebrew.accept(), let brew = Self.brew, arguments.dropFirst().allSatisfy({ ["--cask", "--formula"].contains($0) || BrewList.isToken($0) }) else { return }
        job = title
        log = ""
        message = nil
        forTerminal = nil
        // Written to a file and not to Navaja, so that Homebrew can finish even if Navaja quits.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("navaja-brew-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let output = try? FileHandle(forWritingTo: file) else { return job = nil }
        let process = Process()
        process.executableURL = brew
        process.arguments = arguments
        process.environment = Self.environment()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        guard (try? process.run()) != nil else { return job = nil }
        running = process
        Task {
            @MainActor func readLog() { if let data = try? Data(contentsOf: file) { let text = String(decoding: data.suffix(200_000), as: UTF8.self); if text != log { log = text } } }
            while process.isRunning {
                try? await Task.sleep(for: .seconds(0.4))
                readLog()
            }
            readLog()
            try? output.close()
            try? FileManager.default.removeItem(at: file)
            running = nil
            if process.terminationReason == .uncaughtSignal || process.terminationStatus == 130 {
                message = String(localized: "Stopped.")
            } else if process.terminationStatus != 0 {
                if BrewList.needsTerminal(log) {
                    forTerminal = arguments
                    message = String(localized: "This one asks for your Mac's password. Finish it in Terminal.")
                } else {
                    message = BrewList.problem(log) ?? String(localized: "Homebrew could not finish. See Details.")
                }
            }
            await load()
            job = nil
        }
    }

    /// As Control-C does, so Homebrew can clean up.
    func stop() { running?.interrupt() }

    /// A small file that Terminal opens and runs. The names in it were checked before.
    func openInTerminal() {
        guard let forTerminal, let brew = Self.brew else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Homebrew.command")
        let text = "#!/bin/zsh\nrm -f \"$0\"\n\(brew.path) \(forTerminal.joined(separator: " "))\n"
        try? FileManager.default.removeItem(at: file)
        guard FileManager.default.createFile(atPath: file.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o700]) else { return }
        NSWorkspace.shared.open(file)
        self.forTerminal = nil
        message = nil
    }
}
