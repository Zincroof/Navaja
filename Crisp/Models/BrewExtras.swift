import Foundation

/// The app list to take to another Mac, lists from other people, and which of your own apps Homebrew can look after.
enum BrewExtras {
    // MARK: The app list

    /// A saved list of apps, in the format Homebrew itself uses (a Brewfile).
    struct AppList: Equatable {
        var lists: [String] = []
        var tools: [String] = []
        var apps: [String] = []
        /// Lines for something Navaja does not install, such as App Store apps.
        var skipped = 0

        var isEmpty: Bool { lists.isEmpty && tools.isEmpty && apps.isEmpty }
    }

    static func file(_ packages: [BrewList.Package], lists: [String]) -> String {
        let wanted = packages.filter { $0.installed != nil && $0.isWanted }
        let used = Set(lists + wanted.compactMap { list(of: $0.token) }).sorted()
        func lines(_ word: String, _ names: [String]) -> [String] { names.sorted().map { "\(word) \"\($0)\"" } }
        return (["# Open this with Navaja, or run: brew bundle --file=Brewfile"] + lines("tap", used)
                + lines("brew", wanted.filter { !$0.isApp }.map(\.token)) + lines("cask", wanted.filter(\.isApp).map(\.token))).joined(separator: "\n") + "\n"
    }

    /// Reads names only. A Brewfile is a program, and Navaja never runs it.
    static func read(_ text: String) -> AppList {
        var found = AppList()
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty && !line.hasPrefix("#") {
            guard let match = line.firstMatch(of: /^(tap|brew|cask)[\s(]+["']([^"']+)["']/), BrewList.isToken(String(match.2)) else {
                found.skipped += 1
                continue
            }
            let name = String(match.2)
            switch match.1 {
            case "tap": if isList(name) { add(name, to: &found.lists) } else { found.skipped += 1 }
            case "brew": add(name, to: &found.tools)
            default: add(name, to: &found.apps)
            }
        }
        return found
    }

    private static func add(_ name: String, to list: inout [String]) { if !list.contains(name) { list.append(name) } }

    /// What is on the list and not on this Mac.
    static func missing(_ list: AppList, installed: [BrewList.Package]) -> [BrewList.Package] {
        func last(_ token: String) -> String { token.split(separator: "/").last.map(String.init) ?? token }
        let here = Set(installed.filter { $0.installed != nil }.map { ($0.isApp ? "cask " : "formula ") + last($0.token) })
        let all = list.apps.map { BrewList.Package(token: $0, isApp: true, name: $0) } + list.tools.map { BrewList.Package(token: $0, isApp: false, name: $0) }
        return all.filter { !here.contains(($0.isApp ? "cask " : "formula ") + last($0.token)) }
    }

    // MARK: Lists from other people, which Homebrew calls taps

    struct List: Identifiable, Equatable {
        /// "owner/name"
        let name: String
        var isTrusted: Bool
        var website: URL?
        var count: Int
        var id: String { name }
    }

    /// From `brew tap-info --json --installed`, without Homebrew's own.
    static func lists(_ data: Data) -> [List] {
        struct Tap: Decodable { let name: String; let official: Bool?; let trusted: Bool?; let remote: String?; let formula_names: [String]?; let cask_tokens: [String]? }
        return ((try? JSONDecoder().decode([Tap].self, from: data)) ?? []).filter { $0.official != true }.map {
            List(name: $0.name, isTrusted: $0.trusted ?? true, website: AppUpdates.web($0.remote), count: ($0.formula_names?.count ?? 0) + ($0.cask_tokens?.count ?? 0))
        }.sorted { $0.name < $1.name }
    }

    /// "owner/name", also from a GitHub address.
    static func listName(_ text: String) -> String? {
        var name = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for start in ["brew tap ", "https://", "www.", "github.com/"] where name.hasPrefix(start) { name.removeFirst(start.count) }
        if name.hasSuffix("/") { name.removeLast() }
        if name.hasSuffix(".git") { name.removeLast(4) }
        name = name.replacingOccurrences(of: "/homebrew-", with: "/")
        return isList(name) ? name : nil
    }

    static func isList(_ name: String) -> Bool { BrewList.isToken(name) && name.split(separator: "/", omittingEmptySubsequences: false).count == 2 && !name.hasSuffix("/") }

    /// "owner/name" of "owner/name/tool".
    static func list(of token: String) -> String? {
        let parts = token.split(separator: "/")
        return parts.count == 3 ? parts.prefix(2).joined(separator: "/") : nil
    }

    // MARK: Apps you installed yourself

    /// Names in Homebrew's list that could be this app. Each is checked against the app later.
    static func guesses(for app: String, in names: [String], most: Int = 6) -> [String] {
        func plain(_ text: String) -> String { text.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }
        let name = plain(app)
        guard name.count > 1 else { return [] }
        return names.filter { !$0.contains("@") && plain($0).hasPrefix(name) }.sorted { ($0.count, $0) < ($1.count, $1) }.prefix(most).map { $0 }
    }

    struct Own: Identifiable, Equatable {
        let app: AppUpdates.App
        let token: String
        let latest: String
        /// Homebrew only takes over the same version, unless the app updates itself.
        let isReady: Bool
        var id: String { app.id }
    }

    /// `info` is from `brew info --json=v2 --cask` for the guesses.
    static func own(_ apps: [AppUpdates.App], info: Data, owned: Set<String>, system: [Int], tag: String?) -> [Own] {
        guard let casks = ((try? JSONSerialization.jsonObject(with: info)) as? [String: Any])?["casks"],
              let list = try? JSONSerialization.data(withJSONObject: casks) else { return [] }
        // One with an installer can't be taken over.
        let withApp = Set(((try? BrewList.packages(info)) ?? []).filter { $0.bundle != nil }.map(\.token))
        let found = AppUpdates.matches(list, for: apps.filter { !$0.isFromStore }, owned: owned, system: system, tag: tag)
        return apps.compactMap { app in
            guard let latest = found[app.path], case .homebrew(let token) = latest.source, withApp.contains(token), !owned.contains(token) else { return nil }
            let parts = latest.version.split(separator: ",").map(String.init), new = parts.first ?? latest.version
            return Own(app: app, token: token, latest: new, isReady: latest.updatesItself || parts.contains(app.version ?? "") || parts.contains(app.build ?? ""))
        }
    }

    // MARK: Popular apps

    static let popular = [
        "firefox", "google-chrome", "brave-browser", "thunderbird", "whatsapp", "telegram", "signal", "discord", "slack",
        "spotify", "vlc", "iina", "audacity", "obs", "handbrake-app", "gimp", "inkscape", "krita", "blender", "figma",
        "libreoffice", "obsidian", "notion", "anki", "calibre", "1password", "bitwarden", "the-unarchiver", "keka", "localsend",
        "transmission", "steam", "raycast", "visual-studio-code", "sublime-text", "zed", "iterm2", "ghostty", "github", "postman"
    ]
}
