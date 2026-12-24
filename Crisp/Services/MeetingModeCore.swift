import Foundation

/// Pure state-snapshot and restore planning logic for Meeting Mode.
/// Zero side effects, fully unit-testable on macOS 14+.
enum MeetingModeCore {
    struct Options: Codable, Equatable, Sendable {
        var keepAwake: Bool = true
        var disableGrayscale: Bool = true
        var muteMicOnStart: Bool = false
        var hideDesktopIcons: Bool = false
        var autoEndMinutes: Int = 0
    }

    struct Snapshot: Codable, Equatable, Sendable {
        let wasKeepAwakeActive: Bool?
        let wasGrayscaleEnabled: Bool?
        let wasMicMuted: Bool?
        let wasDesktopIconsVisible: Bool?
        let startedAt: Date
        var autoEndMinutes: Int
    }

    static let allowedAutoEndChoices: [Int] = [0, 30, 45, 60, 90, 120]

    static func isValidAutoEndMinutes(_ minutes: Int) -> Bool {
        minutes >= 0 && minutes <= 240
    }

    static func remainingSeconds(from startedAt: Date, autoEndMinutes: Int, now: Date = Date()) -> Int? {
        guard autoEndMinutes > 0 else { return nil }
        let deadline = startedAt.addingTimeInterval(Double(autoEndMinutes) * 60)
        return max(0, Int(ceil(deadline.timeIntervalSince(now))))
    }

    static func formatRemaining(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func restoreKeepAwakeValue(snapshot: Snapshot) -> Bool? {
        guard let previous = snapshot.wasKeepAwakeActive, !previous else { return nil }
        return false
    }

    static func restoreGrayscaleValue(snapshot: Snapshot) -> Bool? {
        guard let previous = snapshot.wasGrayscaleEnabled, previous else { return nil }
        return true
    }

    static func restoreMicMuteValue(snapshot: Snapshot) -> Bool? {
        snapshot.wasMicMuted
    }

    static func restoreDesktopIconsValue(snapshot: Snapshot) -> Bool? {
        snapshot.wasDesktopIconsVisible
    }

    static func summaryTags(for options: Options) -> [String] {
        var tags: [String] = []
        if options.keepAwake { tags.append(String(localized: "Keep awake")) }
        if options.disableGrayscale { tags.append(String(localized: "Normal color")) }
        if options.muteMicOnStart { tags.append(String(localized: "Mute mic")) }
        if options.hideDesktopIcons { tags.append(String(localized: "Hide desktop")) }
        if options.autoEndMinutes > 0 { tags.append("\(options.autoEndMinutes)m timer") }
        return tags
    }

    static func activeRestoreItems(for snapshot: Snapshot) -> [String] {
        var items: [String] = []
        if restoreKeepAwakeValue(snapshot: snapshot) != nil { items.append(String(localized: "Sleep policy")) }
        if restoreGrayscaleValue(snapshot: snapshot) != nil { items.append(String(localized: "Grayscale filter")) }
        if let wasMuted = restoreMicMuteValue(snapshot: snapshot) {
            items.append(wasMuted ? String(localized: "Mic mute") : String(localized: "Mic unmute"))
        }
        if restoreDesktopIconsValue(snapshot: snapshot) != nil { items.append(String(localized: "Desktop icons")) }
        return items
    }
}
