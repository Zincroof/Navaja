import CoreGraphics

/// The open windows for the window switcher, in the order they are shown.
enum WindowList {
    enum State: Int, Equatable, Sendable { case open, minimized, hidden, otherDesktop }

    enum Scope: String, CaseIterable, Codable, Sendable {
        case all
        case currentSpace
        case currentDisplay

        var label: String {
            switch self {
            case .all: "All Displays & Spaces"
            case .currentSpace: "Current Space"
            case .currentDisplay: "Current Display"
            }
        }
    }

    struct Entry: Equatable, Identifiable, Sendable {
        let id: Int
        let pid: pid_t
        let app: String
        let title: String
        let state: State
        /// From the front, for a window that can be seen.
        let depth: Int?
        /// The display holding this window when known.
        let displayID: CGDirectDisplayID?

        init(
            id: Int,
            pid: pid_t,
            app: String,
            title: String,
            state: State,
            depth: Int?,
            displayID: CGDirectDisplayID? = nil
        ) {
            self.id = id
            self.pid = pid
            self.app = app
            self.title = title
            self.state = state
            self.depth = depth
            self.displayID = displayID
        }
    }

    /// Filters entries by the chosen monitor/Space scope.
    static func filtered(_ entries: [Entry], scope: Scope, currentDisplayID: CGDirectDisplayID?) -> [Entry] {
        switch scope {
        case .all:
            return entries
        case .currentSpace:
            return entries.filter { $0.state != .otherDesktop }
        case .currentDisplay:
            guard let currentDisplayID else { return entries.filter { $0.state != .otherDesktop } }
            return entries.filter { entry in
                guard entry.state != .otherDesktop else { return false }
                guard let displayID = entry.displayID else { return false }
                return displayID == currentDisplayID
            }
        }
    }

    /// Computes a clean grid column count and panel size for thumbnail cards.
    static func gridLayout(
        count: Int,
        maxWidth: CGFloat,
        maxHeight: CGFloat,
        cardWidth: CGFloat = 210,
        cardHeight: CGFloat = 152,
        spacing: CGFloat = 12,
        padding: CGFloat = 16,
        headerHeight: CGFloat = 0
    ) -> (columns: Int, size: CGSize) {
        let safeCount = max(1, count)
        let maxCols = max(1, Int(floor((maxWidth - padding * 2 + spacing) / (cardWidth + spacing))))
        let cols = min(safeCount, min(4, maxCols))
        let rows = Int(ceil(Double(safeCount) / Double(cols)))
        let width = CGFloat(cols) * cardWidth + CGFloat(max(0, cols - 1)) * spacing + padding * 2
        let idealHeight = headerHeight + CGFloat(rows) * cardHeight + CGFloat(max(0, rows - 1)) * spacing + padding * 2
        return (cols, CGSize(width: min(maxWidth, width), height: min(maxHeight, idealHeight)))
    }

    /// The ones that can be seen from front to back, then minimized, hidden and other desktops, each by app and title.
    static func sorted(_ entries: [Entry]) -> [Entry] {
        entries.sorted { a, b in
            if a.state != b.state { return a.state.rawValue < b.state.rawValue }
            if a.state == .open, a.depth != b.depth { return (a.depth ?? .max) < (b.depth ?? .max) }
            let order = a.app.localizedStandardCompare(b.app)
            if order != .orderedSame { return order == .orderedAscending }
            let title = a.title.localizedStandardCompare(b.title)
            return title == .orderedSame ? a.id < b.id : title == .orderedAscending
        }
    }

    /// One press goes to the window used before this one. If no window is in front, to the first.
    static func start(_ entries: [Entry], front: pid_t?) -> Int {
        guard entries.count > 1, let first = entries.first, first.state == .open, first.pid == front else { return 0 }
        return 1
    }

    /// Around the ends.
    static func step(_ index: Int, by offset: Int, count: Int) -> Int {
        count > 0 ? ((index + offset) % count + count) % count : 0
    }
}
