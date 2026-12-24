import Foundation

/// What Scheduled Cleaning looks for, and when.
struct CleaningPlan: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case installers, chatFiles, caches, logs, builds
        var id: String { rawValue }
    }

    enum Every: String, Codable, CaseIterable, Identifiable {
        case day, week, month
        var id: String { rawValue }
    }

    static let key = "navaja.cleaningPlan"
    static let ages = [14, 30, 60, 90]

    var isOn = false
    var every = Every.week
    var kinds: Set<Kind> = [.installers, .caches, .logs]
    /// Only what is older than this many days.
    var days = 30
    /// Shows the list and waits. Off moves everything on it to the Trash.
    var asksFirst = true
    /// When it last ran, or when it was turned on.
    var lastRun: Date?

    /// The next morning it is due, or soon if that has passed.
    func next(now: Date, calendar: Calendar = .current) -> Date? {
        guard isOn, !kinds.isEmpty else { return nil }
        guard let lastRun, lastRun <= now else { return now }
        let unit: Calendar.Component = switch every {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
        guard let day = calendar.date(byAdding: unit, value: 1, to: lastRun) else { return nil }
        return max(now, calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day)
    }

    /// Only something directly inside one of the folders, and never a link that leads elsewhere.
    static func mayMove(_ url: URL, from folders: [URL]) -> Bool {
        guard ![".", "..", "/", ""].contains(url.lastPathComponent),
              (try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return false }
        let folder = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        return folders.contains { $0.resolvingSymlinksInPath().path == folder }
    }

    /// A saved plan can come from a file someone else made.
    var checked: CleaningPlan {
        var plan = self
        if !Self.ages.contains(days) { plan.days = 30 }
        return plan
    }
}

/// Which chat app saved a file, from the note macOS keeps with every download.
enum ChatFiles {
    private static let apps: [(name: String, marks: [String])] = [
        ("WhatsApp", ["whatsapp"]), ("Telegram", ["telegram"]), ("Signal", ["signal", "org.whispersystems.signal-desktop"]), ("Discord", ["discord"]),
        ("Slack", ["slack"]), ("Messages", ["messages", "com.apple.mobilesms", "imagent"]), ("Microsoft Teams", ["microsoft teams", "msteams", "com.microsoft.teams"]),
        ("Messenger", ["messenger"]), ("WeChat", ["wechat", "com.tencent.xinwechat"]), ("LINE", ["line", "jp.naver.line.mac"]), ("Viber", ["viber"]),
        ("Skype", ["skype"]), ("Zoom", ["zoom", "zoom.us", "us.zoom.xos"]), ("Element", ["element"]), ("KakaoTalk", ["kakaotalk"]), ("Mattermost", ["mattermost"])
    ]

    /// "0083;65a1b2c3;Google\x20Chrome;UUID" was saved by "Google Chrome".
    static func savedBy(_ quarantine: String) -> String? {
        let parts = quarantine.split(separator: ";", omittingEmptySubsequences: false)
        guard parts.count > 2, !parts[2].isEmpty else { return nil }
        return parts[2].replacingOccurrences(of: "\\x20", with: " ")
    }

    /// Whole words, so that "Outline" is not "LINE".
    static func app(savedBy agent: String) -> String? {
        let agent = agent.lowercased()
        return apps.first { $0.marks.contains(agent) || agent.hasPrefix($0.marks[0] + " ") }?.name
    }

    /// For files that lost the note: the names WhatsApp gives, and Telegram's own folder.
    static func app(file: String, folder: String) -> String? {
        if folder == "Telegram Desktop" { return "Telegram" }
        return file.contains(/^WhatsApp (Image|Video|Audio|Ptt|Document) \d{4}-\d{2}-\d{2}/) ? "WhatsApp" : nil
    }
}
