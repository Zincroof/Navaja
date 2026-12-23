import CoreGraphics
import Foundation

/// Apps and the places of their windows, saved to bring back later. Never what is in the windows.
struct Workspace: Codable, Identifiable, Equatable {
    struct Window: Codable, Equatable {
        /// The display it was on.
        var display: String
        /// As shares of that display, so it also fits another size.
        var x: Double, y: Double, width: Double, height: Double
    }

    struct App: Codable, Equatable {
        var bundleID: String
        var name: String
        /// From front to back.
        var windows: [Window]
    }

    struct Display: Equatable {
        let id: String
        /// Counted from the top left, as Accessibility does.
        let frame: CGRect
    }

    var id = UUID()
    var name: String
    /// The app in front first.
    var apps: [App]
    var hidesOthers = false
    var shortcut: KeyboardShortcut?

    static func save(_ frame: CGRect, on displays: [Display]) -> Window? {
        func shared(_ display: Display) -> Double {
            let both = display.frame.intersection(frame)
            return both.isNull ? 0 : both.width * both.height
        }
        guard let display = displays.max(by: { shared($0) < shared($1) }), shared(display) > 0 else { return nil }
        let area = display.frame
        return Window(display: display.id, x: (frame.minX - area.minX) / area.width, y: (frame.minY - area.minY) / area.height,
                      width: frame.width / area.width, height: frame.height / area.height)
    }

    /// Where a window goes now. Without its display it goes to the first one, all of it in view.
    static func frame(of window: Window, on displays: [Display]) -> CGRect? {
        let own = displays.first { $0.id == window.display }
        guard let area = (own ?? displays.first)?.frame else { return nil }
        var frame = CGRect(x: area.minX + window.x * area.width, y: area.minY + window.y * area.height,
                           width: window.width * area.width, height: window.height * area.height)
        if own == nil {
            frame.size.width = min(frame.width, area.width)
            frame.size.height = min(frame.height, area.height)
            frame.origin.x = min(max(frame.minX, area.minX), area.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, area.minY), area.maxY - frame.height)
        }
        return CGRect(x: frame.minX.rounded(), y: frame.minY.rounded(), width: frame.width.rounded(), height: frame.height.rounded())
    }

    /// Gives each place to the open window nearest to it, so windows move as little as possible.
    /// Returns, for each window, the number of its place. Windows left over stay where they are.
    static func match(_ windows: [CGRect], to places: [CGRect]) -> [Int?] {
        var result = [Int?](repeating: nil, count: windows.count)
        func distance(_ a: CGRect, _ b: CGRect) -> Double {
            abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height)
        }
        let pairs = windows.indices.flatMap { window in places.indices.map { (window, $0, distance(windows[window], places[$0])) } }
        var taken: Set<Int> = []
        for (window, place, _) in pairs.sorted(by: { $0.2 < $1.2 }) where result[window] == nil && !taken.contains(place) {
            result[window] = place
            taken.insert(place)
        }
        return result
    }

    /// "Workspace 2", with the first number not in use.
    static func newName(_ word: String, besides names: [String]) -> String {
        var number = 1
        while names.contains("\(word) \(number)") { number += 1 }
        return "\(word) \(number)"
    }
}
