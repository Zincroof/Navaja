import CoreGraphics
import Foundation

/// Where each display of a set stands, and its resolution.
struct DisplayLayout: Codable, Equatable {
    struct Spot: Codable, Equatable {
        var x: Int
        var y: Int
        var width: Int
        var height: Int
        var isHiDPI: Bool
        var refreshRate: Double

        func hasSameMode(as other: Spot) -> Bool { width == other.width && height == other.height && isHiDPI == other.isHiDPI }
    }

    var spots: [String: Spot]

    /// One layout is kept for each set of displays.
    var key: String { spots.keys.sorted().joined(separator: "+") }

    func isSame(as other: DisplayLayout) -> Bool {
        spots.count == other.spots.count && spots.allSatisfy { uuid, spot in
            other.spots[uuid].map { $0.x == spot.x && $0.y == spot.y && $0.hasSameMode(as: spot) } ?? false
        }
    }

    enum Step: Equatable { case keep, save, restore }

    /// A layout that changed as displays came, went or woke is macOS's doing; one that
    /// changed while they all stayed is the user's.
    static func step(current: DisplayLayout, saved: DisplayLayout?, setChanged: Bool, justWoke: Bool) -> Step {
        guard let saved else { return .save }
        if saved.isSame(as: current) { return .keep }
        return setChanged || justWoke ? .restore : .save
    }
}

/// The next of the favorites after the one in use, in the list's order.
enum FavoriteOrder {
    static func next(after current: String?, favorites: Set<String>, in list: [String]) -> String? {
        let available = list.filter(favorites.contains)
        guard let first = available.first else { return nil }
        guard let current, let index = available.firstIndex(of: current) else { return first }
        let next = available[(index + 1) % available.count]
        return next == current ? nil : next
    }
}
