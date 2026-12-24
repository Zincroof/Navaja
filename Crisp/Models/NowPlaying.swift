import Foundation

/// What is playing, as NowPlayingHelper reports it.
struct NowPlaying: Equatable {
    var title = ""
    var artist = ""
    var album = ""
    var duration = 0.0
    var isPlaying = false
    var pid: Int32 = 0
    /// Where it was at `date`; it moves on from there by `rate`.
    var position = 0.0
    var rate = 1.0
    var date = Date(timeIntervalSince1970: 0)

    enum Artwork: Equatable { case same, none, new(Data) }

    /// One line of the helper's JSON. nil if it is not one.
    static func read(_ line: Data) -> (item: NowPlaying?, artwork: Artwork)? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        let artwork: Artwork = (json["artwork"] as? String).map { text in
            Data(base64Encoded: text).flatMap { $0.isEmpty ? nil : .new($0) } ?? .none
        } ?? .same
        guard let title = json["title"] as? String, !title.isEmpty else { return (nil, artwork) }
        func number(_ key: String) -> Double? { (json[key] as? NSNumber)?.doubleValue }
        let playing = json["playing"] as? Bool ?? false, rate = number("playbackrate") ?? 1
        return (NowPlaying(title: title, artist: json["artist"] as? String ?? "", album: json["album"] as? String ?? "", duration: max(0, number("duration") ?? 0),
                           isPlaying: playing, pid: Int32(clamping: Int(number("pid") ?? 0)), position: number("elapsedtime") ?? 0,
                           rate: rate > 0 ? rate : 1, date: number("timestamp").map(Date.init(timeIntervalSince1970:)) ?? Date()), artwork)
    }

    struct Song: Equatable { var title: String, artist: String }

    /// The songs after the one that plays. nil if the line is about something else.
    static func readQueue(_ line: Data) -> [Song]? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let songs = json["queue"] as? [[String]] else { return nil }
        return songs.dropFirst().prefix(20).compactMap { $0.count == 2 && !$0[0].isEmpty ? Song(title: $0[0], artist: $0[1]) : nil }
    }

    func elapsed(at now: Date) -> Double {
        let moved = isPlaying ? max(0, now.timeIntervalSince(date)) * rate : 0
        return min(max(0, position + moved), duration > 0 ? duration : .greatestFiniteMagnitude)
    }

    static func clock(_ seconds: Double) -> String {
        let all = Int(min(max(0, seconds), 360_000)), hours = all / 3600
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, all / 60 % 60, all % 60) : String(format: "%d:%02d", all / 60, all % 60)
    }
}

/// Where the notch is on a screen, and what is drawn around it.
struct NotchGeometry: Equatable {
    var screen: CGRect
    var notch: CGRect
    /// false: a screen without one, where the middle of the top edge stands in.
    var isReal: Bool

    static let cornerRadius = 12.0
    static let sideWidth = 34.0
    static let openWidth = 480.0

    init?(screen: CGRect, leftWidth: Double?, rightWidth: Double?, topInset: Double, menuBarHeight: Double, standsIn: Bool) {
        self.screen = screen
        if let leftWidth, let rightWidth, topInset > 0, screen.width - leftWidth - rightWidth > 20 {
            isReal = true
            notch = CGRect(x: screen.minX + leftWidth, y: screen.maxY - topInset, width: screen.width - leftWidth - rightWidth, height: topInset)
        } else {
            guard standsIn else { return nil }
            isReal = false
            let height = max(24, min(menuBarHeight, 40))
            notch = CGRect(x: screen.midX - 90, y: screen.maxY - height, width: 180, height: height)
        }
    }

    /// The part that waits for the pointer. Without a notch only the very edge does, so that
    /// the menu bar stays usable.
    func sensor(showsSides: Bool) -> CGRect {
        guard isReal else { return CGRect(x: notch.minX, y: screen.maxY - 3, width: notch.width, height: 3) }
        return showsSides ? notch.insetBy(dx: -Self.sideWidth, dy: 0) : notch
    }

    /// Wide enough for a button for each page beside the notch.
    func open(bodyHeight: Double, pages: Int = 1) -> CGRect {
        hanging(width: max(Self.openWidth, notch.width + 80, notch.width + 2 * (Double(pages) * 29 + 26)), height: notch.height + bodyHeight)
    }

    /// A notification, below the notch.
    var banner: CGRect { hanging(width: max(360, notch.width + 40), height: notch.height + 58) }

    var level: CGRect { hanging(width: notch.width + 2 * 96, height: notch.height) }

    private func hanging(width: Double, height: Double) -> CGRect {
        CGRect(x: notch.midX - width / 2, y: screen.maxY - height, width: width, height: height)
    }
}
