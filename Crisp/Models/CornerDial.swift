import CoreGraphics

/// Scrolling in a corner of the screen turns a dial.
struct CornerDial {
    enum Corner: String, CaseIterable, Codable { case topLeft, topRight, bottomLeft, bottomRight }
    enum Action: String, CaseIterable, Codable { case nothing, brightness, volume, keyboardLight }

    /// How far from both edges still counts as the corner, in points.
    static let reach = 32.0
    /// Finger travel for one step.
    static let travel = 24.0

    /// `screen` and the point count from the top left, as events do.
    static func corner(at point: CGPoint, of screen: CGRect) -> Corner? {
        guard screen.contains(point) else { return nil }
        let left = point.x - screen.minX < reach, right = screen.maxX - point.x <= reach
        let top = point.y - screen.minY < reach, bottom = screen.maxY - point.y <= reach
        guard left || right, top || bottom else { return nil }
        return top ? (left ? .topLeft : .topRight) : (left ? .bottomLeft : .bottomRight)
    }

    struct Scroll {
        /// Up is positive, however macOS is set to scroll.
        var distance: Double
        /// A wheel's notch, not fingers on a trackpad.
        var isNotch = false
        var begins = false
        /// The scroll goes on by itself after the fingers left.
        var coasts = false
    }

    private var isTurning = false
    private var rest = 0.0

    /// Whether the dial takes the scroll away from the app, and how many steps to turn. A scroll that began outside
    /// the corner stays with its app, and one that began in it never reaches an app.
    mutating func turn(_ scroll: Scroll, inCorner: Bool) -> (takes: Bool, steps: Int) {
        if scroll.isNotch {
            isTurning = false
            rest = 0
            return (inCorner, inCorner ? (scroll.distance > 0 ? 1 : scroll.distance < 0 ? -1 : 0) : 0)
        }
        if scroll.begins {
            isTurning = inCorner
            rest = 0
        }
        guard isTurning else { return (false, 0) }
        guard !scroll.coasts else { return (true, 0) }
        // Turning back answers at once.
        if rest * scroll.distance < 0 { rest = 0 }
        rest += scroll.distance
        let steps = (rest / Self.travel).rounded(.towardZero)
        rest -= steps * Self.travel
        return (true, Int(max(-3, min(3, steps))))
    }
}
