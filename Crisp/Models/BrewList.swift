import Foundation

/// What Homebrew says, read into a list.
enum BrewList {
    struct Package: Identifiable, Equatable {
        /// What Homebrew calls it.
        let token: String
        /// An app or another ready-made program, which Homebrew calls a cask.
        let isApp: Bool
        var name: String
        var about = ""
        var homepage: URL?
        /// Nil if not on this Mac.
        var installed: String?
        var latest = ""
        /// Asked for, not only needed by another.
        var isWanted = true
        var isOutdated = false
        /// Kept at its version.
        var isPinned = false
        /// Homebrew will drop it, or has.
        var isRetired = false
        /// "Firefox.app"
        var bundle: String?

        var id: String { (isApp ? "cask " : "formula ") + token }
        var canUpdate: Bool { isOutdated && !isPinned }
    }

    private struct Info: Decodable {
        struct Formula: Decodable {
            struct Versions: Decodable { let stable: String? }
            struct Installed: Decodable { let version: String; let installed_on_request: Bool? }
            let name: String, full_name: String?
            let desc: String?, homepage: String?, versions: Versions?, installed: [Installed]?
            let outdated: Bool?, pinned: Bool?, deprecated: Bool?, disabled: Bool?, revision: Int?
        }
        struct Cask: Decodable {
            struct Artifact: Decodable {
                let app: String?
                private enum Keys: String, CodingKey { case app }
                init(from decoder: Decoder) throws {
                    // Each kind of artifact has its own shape. Only apps matter here.
                    var list = try? decoder.container(keyedBy: Keys.self).nestedUnkeyedContainer(forKey: .app)
                    app = try? list?.decode(String.self)
                }
            }
            let token: String, full_token: String?
            let name: [String]?, desc: String?, homepage: String?, version: String?, installed: String?
            let outdated: Bool?, pinned: Bool?, deprecated: Bool?, disabled: Bool?, artifacts: [Artifact]?
        }
        let formulae: [Formula]?, casks: [Cask]?
    }

    private struct Outdated: Decodable {
        struct One: Decodable { let name: String; let current_version: String; let pinned: Bool? }
        let formulae: [One]?, casks: [One]?
    }

    /// From `brew info --json=v2`.
    static func packages(_ data: Data) throws -> [Package] {
        let info = try JSONDecoder().decode(Info.self, from: data)
        let formulae = (info.formulae ?? []).map { one in
            Package(token: one.full_name ?? one.name, isApp: false, name: one.name, about: one.desc ?? "", homepage: web(one.homepage),
                    installed: one.installed?.last?.version, latest: one.versions?.stable ?? "",
                    isWanted: one.installed?.contains { $0.installed_on_request ?? true } ?? true,
                    isOutdated: one.outdated ?? false, isPinned: one.pinned ?? false, isRetired: (one.deprecated ?? false) || (one.disabled ?? false))
        }
        let apps = (info.casks ?? []).map { one in
            Package(token: one.full_token ?? one.token, isApp: true, name: one.name?.first ?? one.token, about: one.desc ?? "", homepage: web(one.homepage),
                    installed: one.installed.map(short), latest: short(one.version ?? ""), isOutdated: one.outdated ?? false, isPinned: one.pinned ?? false,
                    isRetired: (one.deprecated ?? false) || (one.disabled ?? false), bundle: one.artifacts?.lazy.compactMap(\.app).first)
        }
        return sorted(formulae + apps)
    }

    /// From `brew outdated --json=v2`.
    static func mark(_ packages: [Package], outdated data: Data) throws -> [Package] {
        let list = try JSONDecoder().decode(Outdated.self, from: data)
        var newer: [String: Outdated.One] = [:]
        for one in list.formulae ?? [] { newer["formula " + one.name] = one }
        for one in list.casks ?? [] { newer["cask " + one.name] = one }
        return packages.map { package in
            var package = package
            // From someone else's list, "owner/list/name" here is only "name" there.
            let last = package.token.split(separator: "/").last.map(String.init) ?? package.token
            let found = newer[package.id] ?? newer[(package.isApp ? "cask " : "formula ") + last]
            package.isOutdated = found != nil
            if let found {
                package.latest = short(found.current_version)
                package.isPinned = found.pinned ?? package.isPinned
            }
            return package
        }
    }

    static func sorted(_ packages: [Package]) -> [Package] {
        packages.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    /// From `brew search`: the closest names first.
    static func found(_ text: String, for query: String, most: Int = 20) -> [String] {
        let names = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { isToken($0) }
        let query = query.lowercased()
        func rank(_ name: String) -> Int { name == query ? 0 : name.hasPrefix(query) ? 1 : 2 }
        return Array(names.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element).prefix(most))
    }

    /// A name that is safe to hand to Homebrew: never an option, and never a file on this Mac.
    static func isToken(_ text: String) -> Bool {
        guard let first = text.first, first.isASCII, first.isLetter || first.isNumber, text.count <= 200 else { return false }
        return text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "@+._-/".contains($0)) } && !text.contains("..") && !text.contains("//")
            && text.count(where: { $0 == "/" }) < 3 && !text.lowercased().hasSuffix(".rb")
    }

    /// Some installers ask for the Mac's password, which only works in Terminal.
    static func needsTerminal(_ output: String) -> Bool {
        ["sudo: a terminal is required", "sudo: a password is required", "sudo: no tty present", "sudo: unable to read password"].contains { output.contains($0) }
    }

    /// The reason to show from everything Homebrew wrote.
    static func problem(_ output: String) -> String? {
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let index = lines.firstIndex(where: { $0.hasPrefix("Error:") }) else { return nil }
        let first = lines[index].dropFirst("Error:".count).trimmingCharacters(in: .whitespaces)
        // Homebrew ends some with a colon and says the rest on the next lines.
        return first.hasSuffix(":") ? ([first] + lines.dropFirst(index + 1).prefix(3)).joined(separator: " ") : first
    }

    /// "1.2.3,45" has a build number that says nothing.
    private static func short(_ version: String) -> String { version.split(separator: ",").first.map(String.init) ?? version }
    private static func web(_ text: String?) -> URL? { text.flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme) ? $0 : nil } }
}
