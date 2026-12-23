import CoreGraphics

/// The open windows for the window switcher, in the order they are shown.
enum WindowList {
    enum State: Int, Equatable { case open, minimized, hidden, otherDesktop }

    struct Entry: Equatable, Identifiable {
        let id: Int
        let pid: pid_t
        let app: String
        let title: String
        let state: State
        /// From the front, for a window that can be seen.
        let depth: Int?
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
