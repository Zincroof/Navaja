import Foundation

/// Finds the newest version of each app in public lists, and says if it is newer than the one here.
enum AppUpdates {
    struct App: Equatable, Identifiable {
        let path: String
        let bundleID: String
        var version: String?
        var build: String?
        var isFromStore = false
        /// Where the app itself looks for updates.
        var feed: URL?

        var id: String { path }
        var file: String { (path as NSString).lastPathComponent }
        var name: String { (file as NSString).deletingPathExtension }
        var shown: String { version ?? build ?? "" }
    }

    struct Latest: Equatable {
        enum Source: Equatable { case homebrew(String), store, developer }
        let source: Source
        let version: String
        var download: URL?
        var website: URL?
        /// The app gets its updates by itself once it is open.
        var updatesItself = false
    }

    // MARK: Versions

    /// "27.1.0-58756" to 27, 1, 0, 58756.
    static func numbers(_ version: String) -> [Int]? {
        let parts = version.split { !($0.isASCII && $0.isNumber) }
        let numbers = parts.compactMap { Int($0) }
        return parts.isEmpty || numbers.count != parts.count ? nil : numbers
    }

    static func order(_ one: [Int], _ two: [Int]) -> ComparisonResult {
        for index in 0..<max(one.count, two.count) {
            let left = index < one.count ? one[index] : 0, right = index < two.count ? two[index] : 0
            if left != right { return left < right ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    /// Nil when the two can't be compared. A list can give "version,build".
    static func isNewer(_ latest: String, than app: App) -> Bool? {
        let parts = latest.split(separator: ",").map(String.init)
        let version = app.version.flatMap(numbers), build = app.build.flatMap(numbers), known = [version, build].compactMap { $0 }
        guard let first = parts.first.flatMap(numbers), !known.isEmpty else { return nil }
        if known.contains(where: { order(first, $0) == .orderedSame }) { return false }
        // 10023 and 4.1.5 are not the same kind of number.
        guard let mine = known.first(where: { ($0[0] >= 1000) == (first[0] >= 1000) }) else { return nil }
        // 9.9.0.4893 is 9.9.0 with its build number.
        if mine.count >= 3, first.count > mine.count, Array(first.prefix(mine.count)) == mine { return false }
        if order(first, mine) == .orderedDescending { return true }
        // Some apps say another version than their list does, but have the same build number.
        if parts.count > 1, parts[1].allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), let theirs = numbers(parts[1]),
           let build, theirs.count > 1, theirs.count == build.count {
            return order(theirs, build) == .orderedDescending
        }
        return false
    }

    /// "1.0 → 1.1", or only the new one when the app counts in another way than its list.
    static func change(from app: App, to latest: String) -> (from: String?, to: String) {
        let new = latest.split(separator: ",").first.map(String.init) ?? latest
        guard let old = numbers(app.shown), let next = numbers(new), order(next, old) == .orderedDescending else { return (nil, new) }
        return (app.shown, new)
    }

    /// "13" or "14.2" on this macOS.
    static func runs(_ minimum: String?, on system: [Int]) -> Bool {
        minimum.flatMap(numbers).map { order($0, system) != .orderedDescending } ?? true
    }

    // MARK: Homebrew's list of apps

    /// Homebrew's name for the system, as in its list.
    static func tag(system: Int, isArm: Bool) -> String? {
        [14: "sonoma", 15: "sequoia", 26: "tahoe", 27: "golden_gate"][system].map { (isArm ? "arm64_" : "") + $0 }
    }

    /// The best match in the list for each app, by path. `owned` is what Homebrew installed here.
    static func matches(_ list: Data, for apps: [App], owned: Set<String>, system: [Int], tag: String?) -> [String: Latest] {
        guard let casks = (try? JSONSerialization.jsonObject(with: list)) as? [[String: Any]] else { return [:] }
        var byFile: [String: [App]] = [:], byID: [String: [App]] = [:]
        for app in apps {
            byFile[app.file.lowercased(), default: []].append(app)
            byID[app.bundleID.lowercased(), default: []].append(app)
        }
        var best: [String: (rank: Int, latest: Latest)] = [:]
        for cask in casks {
            guard let token = cask["token"] as? String, let artifacts = cask["artifacts"] as? [[String: Any]] else { continue }
            let files = Set(artifacts.flatMap { artifact -> [String] in
                guard artifact["app"] != nil else { return [] }
                return strings(artifact["app"]) + strings(artifact["target"])
            }.map { ($0 as NSString).lastPathComponent.lowercased() })
            let named = files.flatMap { byFile[$0] ?? [] }
            let ids = Set(artifacts.flatMap { strings($0["uninstall"]) + strings($0["zap"]) }.compactMap(identifier))
            // An installer has no app name to go by, so its cleanup list must name the app.
            let found = named.isEmpty && files.isEmpty && !token.contains("@") ? ids.flatMap { byID[$0] ?? [] } : named
            guard !found.isEmpty, let latest = latest(cask, token: token, system: system, tag: tag) else { continue }
            for app in found {
                let isOwned = owned.contains(token), id = app.bundleID.lowercased()
                // Two apps can have the same name. The maker is the start of the identifier.
                let maker = id.split(separator: ".").prefix(2).joined(separator: ".") + "."
                guard isOwned || ids.isEmpty || ids.contains(where: { ($0 + ".").hasPrefix(maker) }) else { continue }
                let rank = (isOwned ? 0 : 1000) + (token.contains("@") ? 500 : 0) + (named.isEmpty ? 200 : 0) + min(token.count, 199)
                if rank < best[app.path]?.rank ?? .max { best[app.path] = (rank, latest) }
            }
        }
        return best.mapValues(\.latest)
    }

    private static func latest(_ cask: [String: Any], token: String, system: [Int], tag: String?) -> Latest? {
        let own = tag.flatMap { (cask["variations"] as? [String: [String: Any]])?[$0] } ?? [:]
        let all = cask.merging(own) { $1 }
        guard let version = all["version"] as? String, version != "latest", all["disabled"] as? Bool != true else { return nil }
        if let needs = (all["depends_on"] as? [String: Any])?["macos"] as? [String: [String]] {
            if let least = needs[">="]?.first, !runs(least, on: system) { return nil }
            if let only = needs["=="], !only.contains(where: { numbers($0)?.first == system.first }) { return nil }
        }
        return Latest(source: .homebrew(token), version: version, download: web(all["url"] as? String), website: web(all["homepage"] as? String),
                      updatesItself: all["auto_updates"] as? Bool ?? false)
    }

    /// Every text in it, however deep.
    private static func strings(_ value: Any?) -> [String] {
        switch value {
        case let text as String: [text]
        case let list as [Any]: list.flatMap { strings($0) }
        case let object as [String: Any]: object.values.flatMap { strings($0) }
        default: []
        }
    }

    /// "~/Library/Preferences/com.example.app.plist" to "com.example.app".
    static func identifier(_ path: String) -> String? {
        var name = (path as NSString).lastPathComponent.lowercased()
        for end in [".plist", ".savedstate", ".binarycookies"] where name.hasSuffix(end) { name.removeLast(end.count) }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } }),
              !name.hasPrefix("com.apple.") else { return nil }
        return name
    }

    static func web(_ text: String?) -> URL? { text.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil } }

    // MARK: The App Store

    static func storeURL(_ ids: [String], country: String) -> URL? {
        var address = URLComponents(string: "https://itunes.apple.com/lookup")
        address?.queryItems = [URLQueryItem(name: "bundleId", value: ids.joined(separator: ",")), URLQueryItem(name: "entity", value: "desktopSoftware"),
                               URLQueryItem(name: "country", value: country.lowercased())]
        return address?.url
    }

    /// By bundle identifier.
    static func store(_ data: Data, system: [Int]) -> [String: Latest] {
        struct Answer: Decodable {
            struct One: Decodable { let bundleId: String; let version: String; let trackViewUrl: String?; let minimumOsVersion: String? }
            let results: [One]
        }
        let list = (try? JSONDecoder().decode(Answer.self, from: data))?.results ?? []
        return Dictionary(list.filter { runs($0.minimumOsVersion, on: system) }.map { ($0.bundleId, Latest(source: .store, version: $0.version, website: web($0.trackViewUrl))) },
                          uniquingKeysWith: { first, _ in first })
    }

    // MARK: The app's own list

    /// The newest one in a Sparkle feed that runs here. "version,build", as in Homebrew's list.
    static func feed(_ data: Data, system: [Int]) -> Latest? {
        let reader = FeedReader(), parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { return nil }
        let fit = reader.items.filter { $0["channel"] == nil && runs($0["minimumSystemVersion"], on: system) && ($0["os"] ?? "macos") == "macos" }
        guard let item = fit.max(by: { order(numbers($0["version"] ?? "") ?? [], numbers($1["version"] ?? "") ?? []) == .orderedAscending }),
              let build = item["version"] else { return nil }
        return Latest(source: .developer, version: item["shortVersionString"].map { "\($0),\(build)" } ?? build, download: web(item["url"]), updatesItself: true)
    }

    private final class FeedReader: NSObject, XMLParserDelegate {
        var items: [[String: String]] = []
        private var item: [String: String]?
        private var text = "", isInDeltas = false

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            if name == "item" { item = [:] }
            if name == "sparkle:deltas" { isInDeltas = true }
            guard name == "enclosure", !isInDeltas else { return }
            for (key, value) in attributes { item?[key.replacingOccurrences(of: "sparkle:", with: "")] = value }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "sparkle:deltas" { isInDeltas = false }
            if name == "item", let done = item {
                items.append(done)
                item = nil
            } else if name.hasPrefix("sparkle:"), !isInDeltas {
                item?[String(name.dropFirst("sparkle:".count))] = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }
}
