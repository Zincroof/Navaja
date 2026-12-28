import Foundation

// MARK: - Lyrics

/// The words of a song. With times, they can follow it.
struct Lyrics: Equatable, Sendable {
    struct Line: Equatable, Sendable {
        /// Seconds from the start. nil if the words have no times.
        let time: Double?
        let text: String
    }
    enum Problem: Error { case unreadable }

    static let host = "lrclib.net"
    static let mostLines = 1000

    var lines: [Line]
    var isTimed: Bool { lines.first?.time != nil }

    /// The line that is sung at `seconds`. nil before the first one.
    func index(at seconds: Double) -> Int? {
        guard isTimed else { return nil }
        return lines.lastIndex { ($0.time ?? 0) <= seconds + 0.2 }
    }

    // MARK: Asking

    /// Only what these play is looked up without a click.
    static func isMusicPlayer(id: String, category: String) -> Bool {
        category == "public.app-category.music" || ["com.apple.Music", "com.spotify.client", "com.tidal.desktop", "com.deezer.deezer-desktop", "com.coppertino.Vox"].contains(id)
    }

    /// What is asked about a song. nil if too little is known to find the right one.
    struct Question: Hashable, Sendable {
        let title: String, artist: String, album: String
        let seconds: Int

        init?(title: String, artist: String, album: String, duration: Double) {
            var title = Lyrics.clean(title), artist = Lyrics.clean(artist)
            // Channels on video sites put the artist into the title.
            if artist.isEmpty || artist.hasSuffix(" - Topic"), let dash = title.range(of: " - ") {
                artist = String(title[..<dash.lowerBound])
                title = String(title[dash.upperBound...])
            }
            guard !title.isEmpty, !artist.isEmpty, duration.isFinite, (30...1800).contains(duration) else { return nil }
            (self.title, self.artist, self.album, seconds) = (title, artist, String(album.prefix(200)), Int(duration.rounded()))
        }

        var exact: URL? { address("/api/get", album.isEmpty ? [] : [URLQueryItem(name: "album_name", value: album)], hasDuration: true) }
        var search: URL? { address("/api/search", [], hasDuration: false) }

        private func address(_ path: String, _ more: [URLQueryItem], hasDuration: Bool) -> URL? {
            var parts = URLComponents()
            (parts.scheme, parts.host, parts.path) = ("https", Lyrics.host, path)
            parts.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)] + more
                + (hasDuration ? [URLQueryItem(name: "duration", value: "\(seconds)")] : [])
            // A plus sign would be read as a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            return parts.url
        }
    }

    /// Without "(Official Video)" and the like.
    static func clean(_ text: String) -> String {
        let extra = #"\s*[\(\[][^\)\]]*\b(official|video|audio|lyrics?|visuali[sz]er|hd|hq|4k|remaster(ed)?)\b[^\)\]]*[\)\]]"#
        return String(text.prefix(300)).replacingOccurrences(of: extra, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Reading

    private struct Record: Decodable {
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?

        var lyrics: Lyrics? {
            if instrumental == true { return Lyrics(lines: []) }
            let timed = syncedLyrics.map(Lyrics.timed) ?? []
            if !timed.isEmpty { return Lyrics(lines: timed) }
            let plain = plainLyrics.map(Lyrics.plain) ?? []
            return plain.isEmpty ? nil : Lyrics(lines: plain)
        }
    }

    /// No lines means that the song has no words. nil means that nobody has written them down.
    static func read(_ json: Data) throws -> Lyrics? {
        guard json.count < 2 << 20, let record = try? JSONDecoder().decode(Record.self, from: json) else { throw Problem.unreadable }
        return record.lyrics
    }

    /// From a search, the one of the same length. Another version would be out of step.
    static func best(_ json: Data, seconds: Int) throws -> Lyrics? {
        guard json.count < 8 << 20, let records = try? JSONDecoder().decode([Record].self, from: json) else { throw Problem.unreadable }
        let near = records.compactMap { record -> (Double, Lyrics)? in
            guard let duration = record.duration, abs(duration - Double(seconds)) <= 4, let lyrics = record.lyrics else { return nil }
            return (abs(duration - Double(seconds)) + (lyrics.isTimed ? 0 : 10), lyrics)
        }
        return near.min { $0.0 < $1.0 }?.1
    }

    /// Lines such as "[01:02.50] words". One line can have more than one time.
    static func timed(_ text: String) -> [Line] {
        var lines: [Line] = []
        for row in text.split(whereSeparator: \.isNewline).prefix(mostLines) {
            var rest = row.drop { $0 == " " }, times: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]"), let time = seconds(rest[rest.index(after: rest.startIndex)..<end]) {
                times.append(time)
                rest = rest[rest.index(after: end)...].drop { $0 == " " }
            }
            lines += times.prefix(20).map { Line(time: $0, text: String(rest.prefix(300))) }
        }
        return lines.enumerated().sorted { ($0.element.time ?? 0, $0.offset) < ($1.element.time ?? 0, $1.offset) }.map(\.element).prefix(mostLines).map { $0 }
    }

    static func plain(_ text: String) -> [Line] {
        text.trimmingCharacters(in: .whitespacesAndNewlines).split(omittingEmptySubsequences: false) { $0.isNewline }.prefix(mostLines)
            .map { Line(time: nil, text: String($0.prefix(300))) }
            .reduce(into: []) { if !$1.text.isEmpty || $0.last?.text.isEmpty == false { $0.append($1) } }
    }

    private static func seconds(_ text: Substring) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Double(parts[1]), (0..<600).contains(minutes), (0..<60).contains(seconds) else { return nil }
        return Double(minutes * 60) + seconds
    }
}

// MARK: - Bars

/// How loud five parts of the sound are, from low to high. Written by the audio thread and read
/// by the drawing one without waiting: plain memory made once, each level a single word.
final class SoundBands: @unchecked Sendable {
    static let centers = [90.0, 280, 850, 2600, 7500]
    static var count: Int { centers.count }

    private struct Filter { var b0 = 0.0, a1 = 0.0, a2 = 0.0, x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0 }
    private let filters = UnsafeMutablePointer<Filter>.allocate(capacity: SoundBands.count)
    private let loud = UnsafeMutablePointer<Float>.allocate(capacity: SoundBands.count)
    private let heard = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private let rate: Double

    init(rate: Double) {
        self.rate = max(rate, 8000)
        loud.initialize(repeating: 0, count: Self.count)
        heard.initialize(to: 0)
        filters.initialize(repeating: Filter(), count: Self.count)
        for (index, center) in Self.centers.enumerated() {
            let w = 2 * Double.pi * min(center, self.rate * 0.45) / self.rate, alpha = sin(w) / 1.8
            filters[index].b0 = alpha / (1 + alpha)
            filters[index].a1 = -2 * cos(w) / (1 + alpha)
            filters[index].a2 = (1 - alpha) / (1 + alpha)
        }
    }

    deinit { filters.deallocate(); loud.deallocate(); heard.deallocate() }

    /// From 0 to 1.
    var levels: [Double] { (0..<Self.count).map { Double(loud[$0]) } }
    var hasHeardSound: Bool { heard.pointee != 0 }

    /// On the audio thread: no allocation, no locks.
    func take(_ samples: UnsafePointer<Float>, frames: Int, channels: Int) {
        guard frames > 0, channels > 0 else { return }
        let fall = Float(exp(-Double(frames) / rate / 0.12)), sides = min(channels, 2)
        for band in 0..<Self.count {
            var f = filters[band], sum = 0.0
            for frame in 0..<frames {
                var x = Double(samples[frame * channels])
                if sides == 2 { x = (x + Double(samples[frame * channels + 1])) * 0.5 }
                let y = f.b0 * (x - f.x2) - f.a1 * f.y1 - f.a2 * f.y2
                (f.x2, f.x1, f.y2, f.y1) = (f.x1, x, f.y1, y)
                sum += y * y
            }
            if !f.y1.isFinite || !f.y2.isFinite { (f.x1, f.x2, f.y1, f.y2, sum) = (0, 0, 0, 0, 0) }
            filters[band] = f
            let power = sum / Double(frames)
            if power > 1e-10 { heard.pointee = 1 }
            loud[band] = max(Self.height(power, band), loud[band] * fall)
        }
    }

    /// High notes carry less power than low ones, so they count for more.
    static func height(_ power: Double, _ band: Int) -> Float {
        guard power > 1e-10 else { return 0 }
        let decibels = 10 * log10(power) + Double(band) * 3.5
        return Float(min(max((decibels + 52) / 42, 0), 1))
    }
}

// MARK: - Notifications

struct NotchNotice: Equatable, Identifiable {
    var id = UUID()
    var app = ""
    var title: String
    var text: String
    var date: Date

    static let most = 30

    /// From the words in a banner, each with the name macOS gives it, and the banner's own description,
    /// which starts with the app.
    init?(words: [(name: String, value: String)], description: String, date: Date) {
        let words = words.map { (name: $0.name.lowercased(), value: String($0.value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))) }.filter { !$0.value.isEmpty }
        func named(_ name: String) -> String? { words.first { $0.name == name }?.value }
        var title = named("title") ?? "", rest = [named("subtitle"), named("body")].compactMap { $0 }
        if title.isEmpty, rest.isEmpty {
            guard let first = words.first else { return nil }
            title = first.value
            rest = words.dropFirst().prefix(2).map(\.value)
        } else if title.isEmpty { title = rest.removeFirst() }
        (self.title, text, self.date) = (title, rest.joined(separator: "\n"), date)
        if let start = description.range(of: ", " + title) { app = String(description[..<start.lowerBound].prefix(100)) }
    }

    static func add(_ new: [NotchNotice], to old: [NotchNotice]) -> [NotchNotice] { Array((new.reversed() + old).prefix(most)) }

    /// Picks the Accessibility action that dismisses a macOS Notification Center banner without
    /// activating its source app.
    static func dismissAction(from actions: [String]) -> String? {
        if let cancel = actions.first(where: { $0 == "AXCancel" }) {
            return cancel
        }
        let blocked = ["reply", "open", "show", "mute", "settings", "options"]
        let wanted = ["close", "dismiss", "clear"]
        return actions.first { action in
            let lowered = action.lowercased()
            return wanted.contains(where: lowered.contains) && !blocked.contains(where: lowered.contains)
        }
    }
}

// MARK: - Watching

/// Notices when a picture changes, or when it has stopped changing.
struct AreaWatch: Equatable {
    enum Alert: String, CaseIterable, Identifiable {
        case off, changes, stops
        var id: String { rawValue }
    }
    static let side = 32
    static let calm = 10.0

    let alert: Alert
    private var first: [UInt8]?
    private var last: [UInt8]?
    private var changed: Date?

    init(_ alert: Alert) { self.alert = alert }

    /// `cells`: brightness of `side` × `side` parts. True once, when it is time to tell.
    mutating func look(_ cells: [UInt8], at now: Date) -> Bool {
        defer { last = cells }
        guard let first, let last else { first = cells; return false }
        switch alert {
        case .off: return false
        case .changes: return Self.differ(first, cells)
        case .stops:
            if Self.differ(last, cells) { changed = now; return false }
            return changed.map { now.timeIntervalSince($0) >= Self.calm } ?? false
        }
    }

    /// A blinking cursor is a cell or two. That does not count.
    static func differ(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return true }
        return zip(a, b).lazy.filter { abs(Int($0) - Int($1)) > 12 }.prefix(5).count >= 5
    }
}
