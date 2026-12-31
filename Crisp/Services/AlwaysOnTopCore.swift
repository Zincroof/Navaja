import CoreGraphics
import Foundation

/// Pure logic & configuration for Always on Top (PIP live window float + Accessibility raise fallback).
struct PinnedWindowTarget: Identifiable, Equatable, Hashable, Sendable {
    var id: CGWindowID { windowID }
    let windowID: CGWindowID
    let ownerPID: pid_t
    let appName: String
    let title: String
    let bounds: CGRect

    var displayLabel: String {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty || cleanTitle == appName {
            return appName
        }
        return "\(appName) — \(cleanTitle)"
    }
}

enum AlwaysOnTopMode: String, Codable, CaseIterable, Sendable {
    case livePIP
    case focusRaise

    var label: String {
        switch self {
        case .livePIP: return "Live Floating Preview (Screen Recording)"
        case .focusRaise: return "Raise Original Window (Accessibility)"
        }
    }
}

struct AlwaysOnTopConfig: Codable, Equatable, Sendable {
    var mode: AlwaysOnTopMode = .livePIP
    var opacity: Double = 1.0
    var clickThrough: Bool = false
    var showOnAllSpaces: Bool = true
    var showBorder: Bool = true
    var fps: Int = 30
}

enum AlwaysOnTopCore {
    static let excludedOwners: Set<String> = [
        "Window Server", "Dock", "Control Center", "Notification Center", "SystemUIServer", "Spotlight"
    ]

    static func clampedOpacity(_ value: Double) -> Double {
        min(max(value, 0.25), 1.0)
    }

    static func clampedFPS(_ value: Int) -> Int {
        min(max(value, 10), 60)
    }

    /// Filters raw on-screen windows down to meaningful user windows that can be pinned.
    static func filterCandidates(_ raw: [PinnedWindowTarget], ownPID: pid_t) -> [PinnedWindowTarget] {
        raw.filter { item in
            guard item.ownerPID != ownPID else { return false }
            guard !item.appName.isEmpty, !excludedOwners.contains(item.appName) else { return false }
            guard item.bounds.width >= 80, item.bounds.height >= 60 else { return false }
            return true
        }
    }

    /// Computes an aspect-preserving floating preview frame staggered inside the visible screen area.
    static func panelFrame(for sourceSize: CGSize, visibleScreen: CGRect, existingCount: Int) -> CGRect {
        let safeW = max(1, sourceSize.width)
        let safeH = max(1, sourceSize.height)
        let maxW: CGFloat = min(440, max(220, visibleScreen.width * 0.35))
        let maxH: CGFloat = min(320, max(160, visibleScreen.height * 0.35))
        let scale = min(maxW / safeW, maxH / safeH, 1.0)
        let width = max(180, round(safeW * scale))
        let height = max(120, round(safeH * scale))

        let step = CGFloat(existingCount % 6) * 26
        let x = max(visibleScreen.minX + 16, visibleScreen.maxX - width - 24 - step)
        let y = max(visibleScreen.minY + 16, visibleScreen.maxY - height - 24 - step)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Pinned windows that no longer exist. An empty list means the query failed, so nothing is dropped.
    static func closedWindows(pinned: [PinnedWindowTarget], existing: Set<CGWindowID>) -> [PinnedWindowTarget] {
        guard !existing.isEmpty else { return [] }
        return pinned.filter { !existing.contains($0.windowID) }
    }

    static func statusSummary(pinnedCount: Int, mode: AlwaysOnTopMode) -> String {
        if pinnedCount == 0 {
            return "No pinned windows · \(mode == .livePIP ? "Live PIP" : "Focus Raise")"
        }
        return "\(pinnedCount) pinned \(pinnedCount == 1 ? "window" : "windows") on top"
    }

    /// Selects the best matching Accessibility window candidate by exact title + frame proximity.
    static func bestMatchingWindowIndex(
        targetTitle: String,
        targetBounds: CGRect,
        candidates: [(title: String, bounds: CGRect?)]
    ) -> Int? {
        guard !candidates.isEmpty else { return nil }
        var bestIndex: Int?
        var bestScore = Int.min

        for (index, candidate) in candidates.enumerated() {
            var score = 0
            if !targetTitle.isEmpty && candidate.title == targetTitle {
                score += 1000
            }
            if let b = candidate.bounds {
                let dx = abs(b.origin.x - targetBounds.origin.x)
                let dy = abs(b.origin.y - targetBounds.origin.y)
                let dw = abs(b.size.width - targetBounds.size.width)
                let dh = abs(b.size.height - targetBounds.size.height)
                let delta = dx + dy + dw + dh
                if delta < 8 {
                    score += 500
                } else if delta < 60 {
                    score += 200
                } else {
                    score -= Int(min(delta, 400))
                }
            }
            if score > bestScore {
                bestScore = score
                bestIndex = index
            }
        }
        return bestIndex
    }
}
