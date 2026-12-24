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
    /// The commands to finish in Terminal, when they need the Mac's password.
    @Published private(set) var forTerminal: [[String]] = []
    @Published private(set) var lists: [BrewExtras.List] = []
    @Published private(set) var popular: [BrewList.Package] = []
    /// Apps here that Homebrew could look after. Nil until looked for.
    @Published private(set) var own: [BrewExtras.Own]?

    private var running: Process?
    private var search: Task<Void, Never>?
    private var isStopped = false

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
        async let taps = Self.read(brew, ["tap-info", "--json", "--installed"])
        let (all, old) = await (info, outdated)
        lists = BrewExtras.lists(await taps)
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

    // MARK: Popular apps, your own apps and the app list

    private nonisolated static func names(_ file: String) -> [String] {
        ((try? String(contentsOfFile: NSHomeDirectory() + "/Library/Caches/Homebrew/api/" + file, encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline).map(String.init)
    }

    /// Reads Homebrew's list on this Mac, without going online.
    private nonisolated static func about(_ tokens: [String], isApp: Bool) async -> Data {
        // One name it does not know would spoil the whole answer.
        let known = Set(names(isApp ? "cask_names.txt" : "formula_names.txt")), asked = tokens.filter { known.contains($0) }
        guard let brew = await brew, !asked.isEmpty else { return Data() }
        return await read(brew, ["info", "--json=v2", isApp ? "--cask" : "--formula"] + asked)
    }

    func loadPopular() async {
        guard popular.isEmpty else { return }
        popular = (try? BrewList.packages(await Self.about(BrewExtras.popular, isApp: true))) ?? []
    }

    func findOwn() async {
        let version = ProcessInfo.processInfo.operatingSystemVersion, system = [version.majorVersion, version.minorVersion, version.patchVersion]
        own = await Task.detached {
            let apps = AppUpdatesService.installed(), names = Self.names("cask_names.txt")
            let owned = Self.caskroom.map { Set((try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? []) } ?? []
            let guesses = Set(apps.filter { !$0.isFromStore }.flatMap { BrewExtras.guesses(for: $0.name, in: names) }).sorted()
            #if arch(arm64)
            let tag = AppUpdates.tag(system: system[0], isArm: true)
            #else
            let tag = AppUpdates.tag(system: system[0], isArm: false)
            #endif
            return BrewExtras.own(apps, info: await Self.about(guesses, isApp: true), owned: owned, system: system, tag: tag)
        }.value
    }

    /// The packages of a saved list that are not on this Mac, with what Homebrew says about them.
    func missing(_ list: BrewExtras.AppList) async -> [BrewList.Package] {
        let all = BrewExtras.missing(list, installed: packages)
        async let apps = Self.about(all.filter(\.isApp).map(\.token), isApp: true)
        async let tools = Self.about(all.filter { !$0.isApp }.map(\.token), isApp: false)
        let known = await ((try? BrewList.packages(apps)) ?? []) + ((try? BrewList.packages(tools)) ?? [])
        let byID = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return BrewList.sorted(all.map { byID[$0.id] ?? $0 })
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

    /// One after the other, so that one that fails does not stop the rest.
    func installAll(_ list: [BrewList.Package]) {
        start(list.map { (String(localized: "Installing \($0.name)"), ["install", kind($0), $0.token]) }, isOnline: true)
    }
    func takeOver(_ list: [BrewExtras.Own]) {
        start(list.map { (String(localized: "Taking over \($0.app.name)"), ["install", "--cask", "--adopt", $0.token]) }, isOnline: true)
    }

    func addList(_ name: String) { start(String(localized: "Adding \(name)"), ["tap", name], isOnline: true) }
    func removeList(_ list: BrewExtras.List) { start(String(localized: "Removing \(list.name)"), ["untap", list.name]) }
    func trust(_ list: BrewExtras.List) {
        start(list.isTrusted ? String(localized: "Blocking \(list.name)") : String(localized: "Trusting \(list.name)"), [list.isTrusted ? "untrust" : "trust", "--tap", list.name])
    }

    private func kind(_ one: BrewList.Package) -> String { one.isApp ? "--cask" : "--formula" }

    private func start(_ title: String, _ arguments: [String], isOnline: Bool = false) { start([(title, arguments)], isOnline: isOnline) }

    private func start(_ steps: [(title: String, arguments: [String])], isOnline: Bool = false) {
        guard job == nil, !steps.isEmpty, !isOnline || OnlineNotice.homebrew.accept(), let brew = Self.brew,
              steps.allSatisfy({ $0.arguments.dropFirst().allSatisfy { ["--cask", "--formula", "--adopt", "--tap"].contains($0) || BrewList.isToken($0) } }) else { return }
        func title(_ index: Int) -> String { steps.count == 1 ? steps[0].title : String(localized: "\(index + 1) of \(steps.count): \(steps[index].title)") }
        job = title(0)
        log = ""
        message = nil
        forTerminal = []
        isStopped = false
        Task {
            var problems: [String] = []
            for (index, step) in steps.enumerated() where !isStopped {
                job = title(index)
                let before = log
                let isDone = await run(brew, step.arguments, after: before)
                if isStopped || isDone { continue }
                let output = String(log.dropFirst(before.count))
                if BrewList.needsTerminal(output) {
                    forTerminal.append(step.arguments)
                } else {
                    let problem = BrewList.problem(output) ?? String(localized: "Homebrew could not finish. See Details.")
                    problems.append(steps.count == 1 ? problem : "\(step.arguments.last ?? ""): \(problem)")
                }
            }
            if isStopped {
                message = String(localized: "Stopped.")
            } else {
                if !forTerminal.isEmpty {
                    problems.insert(forTerminal.count == 1 ? String(localized: "This one asks for your Mac's password. Finish it in Terminal.")
                                    : String(localized: "\(forTerminal.count) of them ask for your Mac's password. Finish them in Terminal."), at: 0)
                }
                message = problems.isEmpty ? nil : problems.joined(separator: "\n")
            }
            await load()
            if own != nil { await findOwn() }
            job = nil
        }
    }

    /// True if it worked. What it writes goes into the log.
    private func run(_ brew: URL, _ arguments: [String], after before: String) async -> Bool {
        // Written to a file and not to Navaja, so that Homebrew can finish even if Navaja quits.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("navaja-brew-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let output = try? FileHandle(forWritingTo: file) else { return false }
        defer {
            try? output.close()
            try? FileManager.default.removeItem(at: file)
        }
        let process = Process()
        process.executableURL = brew
        process.arguments = arguments
        process.environment = Self.environment()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        guard (try? process.run()) != nil else { return false }
        running = process
        defer { running = nil }
        func readLog() {
            guard let data = try? Data(contentsOf: file) else { return }
            let text = before + String(decoding: data.suffix(200_000), as: UTF8.self)
            if text != log { log = text }
        }
        while process.isRunning {
            try? await Task.sleep(for: .seconds(0.4))
            readLog()
        }
        readLog()
        if process.terminationReason == .uncaughtSignal || process.terminationStatus == 130 { isStopped = true }
        return process.terminationReason == .exit && process.terminationStatus == 0
    }

    /// As Control-C does, so Homebrew can clean up.
    func stop() {
        isStopped = true
        running?.interrupt()
    }

    /// A small file that Terminal opens and runs. The names in it were checked before.
    func openInTerminal() {
        guard !forTerminal.isEmpty, let brew = Self.brew else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Homebrew.command")
        let text = "#!/bin/zsh\nrm -f \"$0\"\n" + forTerminal.map { "\(brew.path) \($0.joined(separator: " "))\n" }.joined()
        try? FileManager.default.removeItem(at: file)
        guard FileManager.default.createFile(atPath: file.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o700]) else { return }
        NSWorkspace.shared.open(file)
        forTerminal = []
        message = nil
    }
}
