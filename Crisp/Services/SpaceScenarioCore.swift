import Foundation

/// Pure Foundation models and matching logic for Named Spaces + Multi-Monitor Scenarios.
/// Restores display resolution/arrangement, audio output, wallpapers, apps, and window frames
/// using 100% public macOS APIs (zero SIP disabled).
enum SpaceScenarioCore {
    struct DisplaySnapshot: Codable, Equatable, Sendable {
        let presetUUID: String
        let name: String
        let width: Int
        let height: Int
        let isHiDPI: Bool
        let refreshRate: Double
        let originX: Int
        let originY: Int
    }

    struct WallpaperSnapshot: Codable, Equatable, Sendable {
        let displayUUID: String
        let filePath: String
    }

    struct AppSnapshot: Codable, Equatable, Sendable {
        let bundleID: String
        let name: String
    }

    struct WindowSnapshot: Codable, Equatable, Sendable {
        let bundleID: String
        let appName: String
        let title: String
        let x: Double
        let y: Double
        let width: Double
        let height: Double
    }

    struct Scenario: Codable, Equatable, Identifiable, Sendable {
        var id: UUID = UUID()
        var name: String
        var symbol: String = "rectangle.3.group"
        var spaceLabel: String = ""
        var displays: [DisplaySnapshot] = []
        var audioOutputUID: String?
        var audioOutputName: String?
        var wallpapers: [WallpaperSnapshot] = []
        var apps: [AppSnapshot] = []
        var windows: [WindowSnapshot] = []
        var restoreDisplays: Bool = true
        var restoreAudio: Bool = true
        var restoreWallpapers: Bool = true
        var restoreApps: Bool = true
        var restoreWindows: Bool = true
        var hideOtherApps: Bool = false
        var autoApplyOnDisplayTopology: Bool = false
        var createdAt: Date = Date()
        var lastAppliedAt: Date?
    }

    struct NamedSpace: Codable, Equatable, Identifiable, Sendable {
        var id: UUID = UUID()
        var index: Int
        var name: String
        var scenarioID: UUID?
    }

    struct Config: Codable, Equatable, Sendable {
        var scenarios: [Scenario] = []
        var namedSpaces: [NamedSpace] = []
        var activeScenarioID: UUID?
        var autoApplyByDisplaySet: Bool = false

        var isActive: Bool {
            !scenarios.isEmpty || !namedSpaces.isEmpty || autoApplyByDisplaySet
        }
    }

    struct WindowCandidate: Equatable, Sendable {
        let index: Int
        let title: String
    }

    struct WindowAssignment: Equatable, Sendable {
        let snapshot: WindowSnapshot
        let candidateIndex: Int
    }

    /// Stable topology key for a set of connected displays, independent of order.
    static func displayTopologyKey(for displays: [DisplaySnapshot]) -> String {
        displays.map(\.presetUUID).sorted().joined(separator: "|")
    }

    /// Stable topology key directly from display UUID strings.
    static func displayTopologyKey(uuids: [String]) -> String {
        uuids.sorted().joined(separator: "|")
    }

    /// Returns the scenario that should auto-apply for a given connected display topology, if any.
    static func matchingAutoScenario(for topologyKey: String, in config: Config) -> Scenario? {
        guard config.autoApplyByDisplaySet, !topologyKey.isEmpty else { return nil }
        return config.scenarios.first { scenario in
            scenario.autoApplyOnDisplayTopology &&
            !scenario.displays.isEmpty &&
            displayTopologyKey(for: scenario.displays) == topologyKey
        }
    }

    /// Matches saved window snapshots for a single app against currently open windows:
    /// exact non-empty title matches first, then positional fallback for remaining windows.
    static func planWindowAssignments(
        snapshots: [WindowSnapshot],
        candidates: [WindowCandidate]
    ) -> [WindowAssignment] {
        var used = Set<Int>()
        var assignments: [WindowAssignment] = []
        var unmatchedSnapshots: [WindowSnapshot] = []

        // Pass 1: exact title match
        for snap in snapshots {
            if !snap.title.isEmpty,
               let match = candidates.first(where: { !used.contains($0.index) && $0.title == snap.title }) {
                used.insert(match.index)
                assignments.append(WindowAssignment(snapshot: snap, candidateIndex: match.index))
            } else {
                unmatchedSnapshots.append(snap)
            }
        }

        // Pass 2: positional fallback among remaining open windows
        let remainingCandidates = candidates.filter { !used.contains($0.index) }
        for (snap, cand) in zip(unmatchedSnapshots, remainingCandidates) {
            used.insert(cand.index)
            assignments.append(WindowAssignment(snapshot: snap, candidateIndex: cand.index))
        }

        return assignments
    }

    struct DisplayOrigin: Equatable, Sendable {
        let id: UInt32
        let x: Int
        let y: Int
    }

    /// Ensures at least one display sits at `(0, 0)` before calling `ArrangementService.restore`,
    /// preventing invalid coordinates when a partial set of displays is connected without the saved main display.
    static func normalizedOrigins(_ origins: [DisplayOrigin]) -> [DisplayOrigin] {
        guard !origins.isEmpty else { return [] }
        if origins.contains(where: { $0.x == 0 && $0.y == 0 }) {
            return origins
        }
        guard let anchor = origins.min(by: { ($0.x, $0.y) < ($1.x, $1.y) }) else {
            return origins
        }
        return origins.map { DisplayOrigin(id: $0.id, x: $0.x - anchor.x, y: $0.y - anchor.y) }
    }

    static func uniqueName(_ base: String, existing: [String]) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = trimmed.isEmpty ? "Scenario" : trimmed
        let existingLower = Set(existing.map { $0.lowercased() })
        if !existingLower.contains(root.lowercased()) { return root }
        var n = 2
        while existingLower.contains("\(root) \(n)".lowercased()) {
            n += 1
        }
        return "\(root) \(n)"
    }

    static func summaryLine(for scenario: Scenario) -> String {
        var parts: [String] = []
        if scenario.restoreDisplays && !scenario.displays.isEmpty {
            let count = scenario.displays.count
            parts.append(count == 1 ? String(localized: "1 display") : String(localized: "\(count) displays"))
        }
        if scenario.restoreAudio, let audio = scenario.audioOutputName, !audio.isEmpty {
            parts.append(audio)
        }
        if scenario.restoreWallpapers && !scenario.wallpapers.isEmpty {
            let count = scenario.wallpapers.count
            parts.append(count == 1 ? String(localized: "1 wallpaper") : String(localized: "\(count) wallpapers"))
        }
        if scenario.restoreApps && !scenario.apps.isEmpty {
            let count = scenario.apps.count
            parts.append(count == 1 ? String(localized: "1 app") : String(localized: "\(count) apps"))
        }
        if scenario.restoreWindows && !scenario.windows.isEmpty {
            let count = scenario.windows.count
            parts.append(count == 1 ? String(localized: "1 window") : String(localized: "\(count) windows"))
        }
        return parts.isEmpty ? String(localized: "Empty scenario") : parts.joined(separator: " · ")
    }

    static func statusSummary(config: Config) -> String {
        if let activeID = config.activeScenarioID,
           let active = config.scenarios.first(where: { $0.id == activeID }) {
            return String(localized: "Active: \(active.name)")
        }
        let sCount = config.scenarios.count
        let spCount = config.namedSpaces.count
        if sCount == 0 && spCount == 0 {
            return String(localized: "Save display, audio, wallpaper, app, and window setups")
        }
        var parts: [String] = []
        if sCount > 0 {
            parts.append(sCount == 1 ? String(localized: "1 scenario") : String(localized: "\(sCount) scenarios"))
        }
        if spCount > 0 {
            parts.append(spCount == 1 ? String(localized: "1 named Space") : String(localized: "\(spCount) named Spaces"))
        }
        return parts.joined(separator: " · ")
    }
}
