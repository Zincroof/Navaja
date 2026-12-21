import CryptoKit
import Foundation

/// Pure local-only matching, headphone classification, and restore planning for hidden GoonMode.
/// Zero disk logging, zero network calls, zero side effects.
enum GoonModeCore {
    struct Config: Codable, Equatable, Sendable {
        var autoDetectEnabled: Bool = false
        var targetDimLevel: Double = 0.55
        var muteIfNoHeadphones: Bool = true
        var alertOnHeadphoneDisconnect: Bool = true
        var muteMic: Bool = true
        var checkWebcam: Bool = true
        var trackStats: Bool = false
        var customKeywords: [String] = []
    }

    /// Strictly local aggregate counts — never stores URLs, site names, or timestamps.
    struct SessionStats: Codable, Equatable, Sendable {
        var sessionCount: Int = 0
        var totalSeconds: Int = 0
        var longestSeconds: Int = 0
        var lastDurationSeconds: Int = 0

        mutating func recordSession(durationSeconds: Int) {
            guard durationSeconds >= 5 else { return }
            sessionCount += 1
            totalSeconds += durationSeconds
            longestSeconds = max(longestSeconds, durationSeconds)
            lastDurationSeconds = durationSeconds
        }

        var averageSeconds: Int {
            guard sessionCount > 0 else { return 0 }
            return totalSeconds / sessionCount
        }
    }

    /// Strictly in-memory snapshot — never persisted to disk.
    struct Snapshot: Equatable, Sendable {
        let previousDimLevels: [String: Double]
        let wasOutputMuted: Bool?
        let wasMicMuted: Bool?
        var didMuteOutput: Bool
        var didMuteMic: Bool
        let triggeredByAutoDetect: Bool
    }

    enum Browser: String, CaseIterable, Sendable {
        case safari = "com.apple.Safari"
        case chrome = "com.google.Chrome"
        case brave = "com.brave.Browser"
        case arc = "company.thebrowser.Browser"
        case edge = "com.microsoft.Edgemac"
        case firefox = "org.mozilla.firefox"

        /// AppleScript returning the front tab URL for browsers that support it.
        var activeTabURLScript: String? {
            switch self {
            case .safari:
                return "tell application \"Safari\" to if (count of windows) > 0 then return URL of current tab of front window"
            case .chrome:
                return "tell application \"Google Chrome\" to if (count of windows) > 0 then return URL of active tab of front window"
            case .brave:
                return "tell application \"Brave Browser\" to if (count of windows) > 0 then return URL of active tab of front window"
            case .arc:
                return "tell application \"Arc\" to if (count of windows) > 0 then return URL of active tab of front window"
            case .edge:
                return "tell application \"Microsoft Edge\" to if (count of windows) > 0 then return URL of active tab of front window"
            case .firefox:
                return nil
            }
        }
    }

    /// Common adult domain tokens checked strictly in RAM against the active browser host.
    static let defaultDomainKeywords: [String] = [
        "pornhub", "xvideos", "xnxx", "xhamster", "redtube", "youporn",
        "tube8", "spankbang", "eporner", "hqporner", "brazzers", "onlyfans",
        "chaturbate", "stripchat", "cam4", "camsoda", "myfreecams",
        "nhentai", "rule34", "e-hentai", "hanime", "fapello", "coomer",
        "erome", "bunkr", "motherless", "beeg", "txxx", "tnaflix", "drtuber",
    ]

    /// CoreAudio FourCC for built-in wired headphone jack data source (`'hdpn'`).
    static let builtInHeadphoneDataSource: UInt32 = 0x6864_706E

    static func clampDimLevel(_ value: Double) -> Double {
        min(max(value, 0.0), 0.85)
    }

    static func extractHost(from urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), let host = url.host, !host.isEmpty {
            return host.lowercased()
        }
        if let url = URL(string: "https://\(trimmed)"), let host = url.host, !host.isEmpty {
            return host.lowercased()
        }
        return nil
    }

    static func matchesSensitiveHost(_ hostOrURL: String, customKeywords: [String] = []) -> Bool {
        guard let host = extractHost(from: hostOrURL) else { return false }
        let labels = host.split(separator: ".").map(String.init)
        let normalizedCustom = customKeywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { $0.count >= 3 }
        let allTokens = defaultDomainKeywords + normalizedCustom
        return allTokens.contains { token in
            if token.contains(".") {
                return host == token || host.hasSuffix(".\(token)")
            }
            return labels.contains(token)
        }
    }

    static func normalizeCustomKeywords(_ raw: String) -> [String] {
        var seen = Set<String>()
        return raw
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0.isWhitespace })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { $0.count >= 3 && seen.insert($0).inserted }
    }

    /// True when the active output device is headphones (Bluetooth, USB, AirPlay, or 3.5mm jack).
    static func isHeadphonesOutput(
        transportType: UInt32?,
        bluetooth: UInt32,
        bluetoothLE: UInt32,
        usb: UInt32,
        airPlay: UInt32,
        builtIn: UInt32,
        dataSource: UInt32?
    ) -> Bool {
        guard let transportType else { return false }
        if transportType == bluetooth || transportType == bluetoothLE || transportType == usb || transportType == airPlay {
            return true
        }
        if transportType == builtIn, dataSource == builtInHeadphoneDataSource {
            return true
        }
        return false
    }

    /// Restores speaker mute state only if GoonMode itself changed it.
    static func restoreOutputMuteValue(snapshot: Snapshot) -> Bool? {
        guard snapshot.didMuteOutput, let wasMuted = snapshot.wasOutputMuted, !wasMuted else { return nil }
        return false
    }

    /// Restores mic mute state only if GoonMode itself changed it.
    static func restoreMicMuteValue(snapshot: Snapshot) -> Bool? {
        guard snapshot.didMuteMic, let wasMuted = snapshot.wasMicMuted, !wasMuted else { return nil }
        return false
    }

    private static let hiddenTriggerHashes: Set<String> = [
        "cb5ae32cbd84a47c77ab4a8e63d9cb3fc416db92cd4cb02d32e05c8aed267aa3",
        "5f661e64b7de3d5b773bc41b898c4546e926e437eee4bda7a57f653e2225d66d",
        "a842abbc4961c3610ea4e8163ba65e6dc02a9f2ed3bb3da2b1e304e65401f845",
        "4c2733abf54ccb0f418600316449c0a3d7bfe21de1894dae833860be7f5f3434",
        "a5e7c002443743c5836758c7d1cd8ddefd9fcf2061daa0efaac683fb99966057",
        "fe5084bd433ac361c34d0a810458ba8bad3f288db04399b36c2cd169a3271ab4",
    ]

    static func isHiddenSearchMatch(_ query: String) -> Bool {
        let lower = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        let digest = SHA256.hash(data: Data(lower.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return hiddenTriggerHashes.contains(digest)
    }

    /// Classic Konami Code keyCode sequence: ↑ ↑ ↓ ↓ ← → ← → B A (macOS virtual key codes).
    struct KonamiTracker: Sendable {
        static let sequence: [UInt16] = [126, 126, 125, 125, 123, 124, 123, 124, 11, 0]
        private var progress = 0

        /// Returns true on the key press that completes the full Konami Code.
        mutating func feed(keyCode: UInt16) -> Bool {
            if keyCode == Self.sequence[progress] {
                progress += 1
                if progress == Self.sequence.count {
                    progress = 0
                    return true
                }
                return false
            }
            // Allow restarting cleanly if the mismatched key begins the sequence (e.g. extra Up).
            if progress >= 2 && keyCode == Self.sequence[0] {
                progress = 2
            } else {
                progress = (keyCode == Self.sequence[0]) ? 1 : 0
            }
            return false
        }
    }

    static func formatElapsed(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}
