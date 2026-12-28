import Foundation

enum NotchPage: String, CaseIterable, Identifiable {
    case home, music, calendar, timers, downloads, notifications, watch, pet
    var id: String { rawValue }
}

/// Counts down to `end`, or waits with `left` seconds to go.
struct NotchTimer: Codable, Equatable, Identifiable {
    static let longest = 24 * 3600.0

    var id = UUID()
    let length: Double
    private(set) var end: Date?
    private var left: Double

    init(seconds: Double, now: Date) {
        length = min(max(seconds, 1), Self.longest)
        left = length
        end = now.addingTimeInterval(length)
    }

    var isRunning: Bool { end != nil }

    func remaining(at now: Date) -> Double { max(0, end.map { min($0.timeIntervalSince(now), Self.longest) } ?? left) }

    mutating func toggle(at now: Date) {
        if isRunning {
            left = remaining(at: now)
            end = nil
        } else {
            end = now.addingTimeInterval(left)
        }
    }

    mutating func add(_ seconds: Double, at now: Date) {
        let new = min(remaining(at: now) + seconds, Self.longest)
        if isRunning { end = now.addingTimeInterval(new) } else { left = new }
    }

    /// Rounded up, so that it says 0:01 until it is over.
    func clock(at now: Date) -> String { NowPlaying.clock(remaining(at: now).rounded(.up)) }

    /// Short enough for the space beside the notch.
    func shortClock(at now: Date) -> String {
        let seconds = remaining(at: now).rounded(.up)
        return seconds < 3600 ? NowPlaying.clock(seconds) : "\(Int((seconds / 60).rounded(.up)))m"
    }
}

/// The address of a video call in an event. Anyone can send an invitation, so only known services count.
enum MeetingLink {
    private static let hosts = ["zoom.us", "zoomgov.com", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com",
                                "facetime.apple.com", "whereby.com", "meet.jit.si", "chime.aws", "gotomeeting.com", "bluejeans.com"]

    static func find(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap({ $0?.prefix(20_000) }).map(String.init) {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let url = match.url, isMeeting(url) { return url }
            }
        }
        return nil
    }

    static func isMeeting(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, let host = url.host?.lowercased() else { return false }
        return hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

/// Two fingers on the trackpad. Counts once for each time they are put down.
struct NotchSwipe {
    enum Direction { case left, right, up, down }
    static let distance = 45.0

    private var x = 0.0, y = 0.0, isDone = false

    /// How far the fingers moved: right and down are positive.
    mutating func move(_ dx: Double, _ dy: Double) -> Direction? {
        guard !isDone else { return nil }
        x += dx
        y += dy
        guard max(abs(x), abs(y)) >= Self.distance, abs(x) > abs(y) * 1.5 || abs(y) > abs(x) * 1.5 else { return nil }
        isDone = true
        return abs(x) > abs(y) ? (x < 0 ? .left : .right) : (y < 0 ? .up : .down)
    }
}

struct DeviceBattery: Equatable, Identifiable {
    let name: String
    let percent: Int
    var id: String { name }

    var symbol: String {
        let name = name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        return has("airpods") ? "airpods" : has("keyboard") ? "keyboard" : has("trackpad") ? "rectangle.and.hand.point.up.left"
            : has("mouse") ? "computermouse" : has("controller", "dualsense", "dualshock", "xbox") ? "gamecontroller" : has("bud", "headphone", "wh-", "wf-", "beats") ? "headphones" : "battery.75percent"
    }

    /// Lowest first. A device that both lists have counts once.
    static func merge(_ levels: [String: Int]...) -> [DeviceBattery] {
        levels.reduce(into: [:]) { $0.merge($1) { first, _ in first } }.filter { (0...100).contains($0.value) }
            .map { DeviceBattery(name: $0.key, percent: $0.value) }.sorted { ($0.percent, $0.name) < ($1.percent, $1.name) }
    }

    /// Headphones, from what `system_profiler -json SPBluetoothDataType` prints. The emptier side counts, not the case.
    static func headphones(_ json: Data) -> [String: Int] {
        guard let all = try? JSONSerialization.jsonObject(with: json) as? [String: Any], let parts = all["SPBluetoothDataType"] as? [[String: Any]] else { return [:] }
        var levels: [String: Int] = [:]
        for case let (name, facts as [String: Any]) in parts.flatMap({ $0["device_connected"] as? [[String: Any]] ?? [] }).joined() {
            let found = ["Main", "Left", "Right"].compactMap { (facts["device_batteryLevel" + $0] as? String).flatMap { Int($0.filter(\.isNumber)) } }
            if let lowest = found.min() { levels[name] = lowest }
        }
        return levels
    }
}

enum DownloadName {
    /// Browsers add an ending until the file is complete.
    static func final(_ url: URL) -> URL {
        ["download", "crdownload", "part", "partial", "opdownload"].contains(url.pathExtension.lowercased()) ? url.deletingPathExtension() : url
    }
}
