import CryptoKit
import Foundation

struct PodcastOPMLEntry: Equatable, Sendable {
    let title: String
    let feedURL: String
}

struct PodcastEpisode: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var showID: String
    var title: String
    var audioURL: String
    var pubDate: Date?
    var duration: TimeInterval = 0
    var position: TimeInterval = 0
    var isPlayed = false
    var localFilename: String?
    var fileSizeBytes: Int64 = 0
}

struct PodcastShow: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var title: String
    var author: String = ""
    var feedURL: String
    var artworkURL: String?
    var etag: String?
    var lastModified: String?
    var skipIntroSeconds = 0
    var skipOutroSeconds = 0
    var episodes: [PodcastEpisode] = []
}

struct PodcastStats: Codable, Equatable, Sendable {
    var totalListenedSeconds: TimeInterval = 0
    var timeSavedBySpeedSeconds: TimeInterval = 0
    var episodesCompleted = 0
    var secondsByShow: [String: TimeInterval] = [:]
    /// `yyyy-MM-dd`, sorted, no repeats.
    var activeDays: [String] = []

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Days in a row up to today. Yesterday still counts, so the streak is not lost before you listen today.
    func currentStreak(referenceDate: Date = Date(), calendar: Calendar = .current) -> Int {
        let days = Set(activeDays)
        var day = referenceDate
        if !days.contains(Self.dayKey(day, calendar: calendar)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while days.contains(Self.dayKey(day, calendar: calendar)) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    func topShows(shows: [PodcastShow], limit: Int = 5) -> [(id: String, title: String, seconds: TimeInterval)] {
        let titles = Dictionary(shows.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        return secondsByShow
            .filter { $0.value > 0 }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(limit)
            .map { (id: $0.key, title: titles[$0.key] ?? $0.key, seconds: $0.value) }
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(s)s" }
        return "\(s)s"
    }
}

struct PodcastLibrary: Codable, Equatable, Sendable {
    var shows: [PodcastShow] = []
    var stats = PodcastStats()
    var playbackRate: Float = 1.0
    var cacheLimitMB = 500
    var autoDeletePlayed = true
    var notifyNewEpisodes = false
    var lastShowID: String?
    var lastEpisodeID: String?
}

enum PodcastLibraryFile {
    struct Loaded: Sendable {
        var library = PodcastLibrary()
        var damagedCopy: URL?
        /// Set when the file is there but could not be read or moved: it must not be written over.
        var isBlocked = false
    }

    static func load(from url: URL, now: Date = Date()) -> Loaded {
        guard let data = try? Data(contentsOf: url) else {
            return Loaded(isBlocked: FileManager.default.fileExists(atPath: url.path))
        }
        if let library = try? JSONDecoder().decode(PodcastLibrary.self, from: data) { return Loaded(library: library) }
        let copy = url.deletingLastPathComponent().appendingPathComponent("library-damaged-\(Int(now.timeIntervalSince1970)).json")
        do { try FileManager.default.moveItem(at: url, to: copy) } catch { return Loaded(isBlocked: true) }
        return Loaded(damagedCopy: copy)
    }
}

struct ParsedPodcastFeed: Equatable, Sendable {
    var title: String
    var author: String
    var artworkURL: String?
    var episodes: [PodcastEpisode]
}

private func isWebURL(_ string: String) -> Bool {
    guard let url = URL(string: string), let scheme = url.scheme?.lowercased(), url.host?.isEmpty == false else { return false }
    return scheme == "http" || scheme == "https"
}

// MARK: OPML

enum PodcastOPML {
    static func parse(data: Data) -> [PodcastOPMLEntry] {
        let handler = OPMLHandler()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = handler
        parser.parse()
        return handler.entries
    }

    static func export(shows: [PodcastShow]) -> String {
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n  <head><title>Navaja Podcasts</title></head>\n  <body>\n"
        for show in shows {
            xml += "    <outline type=\"rss\" text=\"\(escape(show.title))\" title=\"\(escape(show.title))\" xmlUrl=\"\(escape(show.feedURL))\"/>\n"
        }
        return xml + "  </body>\n</opml>\n"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private final class OPMLHandler: NSObject, XMLParserDelegate {
        var entries: [PodcastOPMLEntry] = []
        private var seen = Set<String>()

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            guard elementName.lowercased() == "outline" else { return }
            let lower = Dictionary(attributes.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
            guard let raw = lower["xmlurl"] else { return }
            let url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isWebURL(url), seen.insert(url.lowercased()).inserted else { return }
            let title = (lower["title"] ?? lower["text"] ?? url).trimmingCharacters(in: .whitespacesAndNewlines)
            entries.append(PodcastOPMLEntry(title: title.isEmpty ? url : title, feedURL: url))
        }
    }
}

// MARK: RSS

enum PodcastRSSParser {
    static func parse(data: Data, feedURL: String) -> ParsedPodcastFeed? {
        let handler = RSSHandler(showID: feedURL)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = handler
        guard parser.parse() || !handler.episodes.isEmpty, handler.sawChannel else { return nil }
        return ParsedPodcastFeed(title: handler.title, author: handler.author, artworkURL: handler.artwork, episodes: handler.episodes)
    }

    static func parseDuration(_ raw: String) -> TimeInterval {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, !parts.contains(where: { $0 == nil }) else { return 0 }
        let numbers = parts.compactMap { $0 }
        switch numbers.count {
        case 1: return max(0, numbers[0])
        case 2: return max(0, numbers[0] * 60 + numbers[1])
        case 3: return max(0, numbers[0] * 3600 + numbers[1] * 60 + numbers[2])
        default: return 0
        }
    }

    static func parseRFC2822Date(_ raw: String) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss Z", "dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm:ss zzz"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private final class RSSHandler: NSObject, XMLParserDelegate {
        let showID: String
        var title = "", author = "", artwork: String?
        var episodes: [PodcastEpisode] = []
        var sawChannel = false

        private var path: [String] = []
        private var text = ""
        private var item: [String: String]?
        private var enclosure: String?
        private var inImage = false

        init(showID: String) { self.showID = showID }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            let name = elementName.lowercased()
            path.append(name)
            text = ""
            if name == "channel" { sawChannel = true }
            if name == "item" { item = [:]; enclosure = nil }
            if name == "image", item == nil { inImage = true }
            if name == "enclosure", item != nil, let url = attributes["url"], isWebURL(url.trimmingCharacters(in: .whitespacesAndNewlines)) {
                enclosure = url.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if name == "itunes:image", item == nil, artwork == nil, let href = attributes["href"], isWebURL(href) { artwork = href }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(decoding: CDATABlock, as: UTF8.self) }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
            let name = elementName.lowercased()
            defer { path.removeLast(); text = "" }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if item != nil {
                switch name {
                case "title", "guid", "pubdate", "itunes:duration": if !value.isEmpty { item?[name] = value }
                case "item": finishItem()
                default: break
                }
                return
            }
            switch name {
            case "title" where path.count == 3 && !inImage: if title.isEmpty { title = value }
            case "itunes:author": if author.isEmpty { author = value }
            case "url" where inImage: if artwork == nil, isWebURL(value) { artwork = value }
            case "image": inImage = false
            default: break
            }
        }

        private func finishItem() {
            defer { item = nil; enclosure = nil }
            guard let fields = item, let audio = enclosure else { return }
            let guid = fields["guid"] ?? audio
            episodes.append(PodcastEpisode(
                id: guid, showID: showID, title: fields["title"] ?? guid, audioURL: audio,
                pubDate: fields["pubdate"].flatMap(PodcastRSSParser.parseRFC2822Date),
                duration: fields["itunes:duration"].map(PodcastRSSParser.parseDuration) ?? 0))
        }
    }
}

// MARK: Engine

enum PodcastEngine {
    static let maxEpisodesPerShow = 200

    static func merge(existing: PodcastShow, parsed: ParsedPodcastFeed) -> (updated: PodcastShow, newEpisodes: [PodcastEpisode]) {
        var show = existing
        if !parsed.title.isEmpty { show.title = parsed.title }
        if !parsed.author.isEmpty { show.author = parsed.author }
        if let artwork = parsed.artworkURL { show.artworkURL = artwork }
        let known = Dictionary(existing.episodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var fresh: [PodcastEpisode] = []
        var merged: [PodcastEpisode] = parsed.episodes.map { incoming in
            guard let old = known[incoming.id] else {
                var new = incoming
                new.showID = existing.id
                fresh.append(new)
                return new
            }
            var kept = incoming
            kept.showID = existing.id
            kept.position = old.position
            kept.isPlayed = old.isPlayed
            kept.localFilename = old.localFilename
            kept.fileSizeBytes = old.fileSizeBytes
            if kept.duration == 0 { kept.duration = old.duration }
            return kept
        }
        // Keep downloaded episodes that dropped out of the feed, so their files are not orphaned.
        let ids = Set(merged.map(\.id))
        merged += existing.episodes.filter { !ids.contains($0.id) && $0.localFilename != nil }
        merged.sort { ($0.pubDate ?? .distantPast) > ($1.pubDate ?? .distantPast) }
        // Cap the list, never dropping a downloaded episode.
        var kept: [PodcastEpisode] = []
        for episode in merged where kept.count < maxEpisodesPerShow || episode.localFilename != nil { kept.append(episode) }
        show.episodes = kept
        return (show, fresh)
    }

    static func recordListeningTick(stats: inout PodcastStats, showID: String, realElapsed: TimeInterval, playbackRate: Float, dayKey: String) {
        guard realElapsed > 0, realElapsed <= 30 else { return }
        stats.totalListenedSeconds += realElapsed
        stats.secondsByShow[showID, default: 0] += realElapsed
        stats.timeSavedBySpeedSeconds += max(0, realElapsed * Double(playbackRate - 1))
        if !stats.activeDays.contains(dayKey) {
            stats.activeDays.append(dayKey)
            stats.activeDays.sort()
        }
    }

    /// Downloaded episodes to delete to get under the cap: played first, then oldest.
    static func evictionCandidates(episodes: [PodcastEpisode], cacheLimitBytes: Int64, protectedEpisodeID: String?) -> [PodcastEpisode] {
        var total = episodes.filter { $0.localFilename != nil }.reduce(Int64(0)) { $0 + $1.fileSizeBytes }
        guard total > cacheLimitBytes else { return [] }
        let order = episodes
            .filter { $0.localFilename != nil && $0.id != protectedEpisodeID }
            .sorted {
                if $0.isPlayed != $1.isPlayed { return $0.isPlayed }
                return ($0.pubDate ?? .distantPast) < ($1.pubDate ?? .distantPast)
            }
        var out: [PodcastEpisode] = []
        for episode in order where total > cacheLimitBytes {
            out.append(episode)
            total -= episode.fileSizeBytes
        }
        return out
    }

    static func validHTTPURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https"),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// The https form of a web address. Plain http is never loaded.
    static func secureURL(_ raw: String) -> URL? {
        guard let url = validHTTPURL(raw), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        if parts.scheme?.lowercased() == "http" {
            parts.scheme = "https"
            if parts.port == 80 { parts.port = nil }
        }
        return parts.url
    }

    static func validatedDownloadURL(filename: String, in downloadsDir: URL) -> URL? {
        guard !filename.isEmpty,
              filename != ".", filename != "..",
              !filename.contains("/"), !filename.contains("\\"), !filename.contains("..") else { return nil }
        let base = downloadsDir.standardizedFileURL
        let candidate = base.appendingPathComponent(filename).standardizedFileURL
        guard candidate.path.hasPrefix(base.path + "/") else { return nil }
        return candidate
    }

    static func safeDownloadFilename(episodeID: String, audioURL: String, showID: String = "") -> String {
        let key = showID.isEmpty ? episodeID : "\(showID)\0\(episodeID)"
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        let ext = URL(string: audioURL)?.pathExtension.lowercased() ?? ""
        return digest + "." + (["mp3", "m4a", "aac", "ogg", "wav"].contains(ext) ? ext : "mp3")
    }
}
