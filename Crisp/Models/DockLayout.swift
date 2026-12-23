import CoreGraphics

/// Dock clicks and previews, without the Dock. Everything counts from the top left.
enum DockLayout {
    enum Click: Equatable { case nothing, putAway, bringBack }
    enum Side: Equatable { case bottom, left, right }

    /// What a click on an app's icon does beyond what macOS does. `open`: its windows that can be seen.
    static func click(isInFront: Bool, open: Int, putAway: Int) -> Click {
        if isInFront, open > 0 { return .putAway }
        return open == 0 && putAway > 0 ? .bringBack : .nothing
    }

    /// Whether the Dock can be here at all. Its icons grow to 128 points.
    static func isNear(_ point: CGPoint, display: CGRect) -> Bool {
        point.y > display.maxY - 160 || point.x < display.minX + 160 || point.x > display.maxX - 160
    }

    static func side(of icon: CGRect, display: CGRect) -> Side {
        let gaps: [(Side, Double)] = [(.bottom, abs(display.maxY - icon.maxY)), (.left, abs(icon.minX - display.minX)), (.right, abs(display.maxX - icon.maxX))]
        return gaps.min { $0.1 < $1.1 }?.0 ?? .bottom
    }

    /// Beside the icon, all of it on the display.
    static func panel(_ size: CGSize, icon: CGRect, display: CGRect) -> CGRect {
        let gap = 6.0, edge = 8.0
        var origin = switch side(of: icon, display: display) {
        case .bottom: CGPoint(x: icon.midX - size.width / 2, y: icon.minY - gap - size.height)
        case .left: CGPoint(x: icon.maxX + gap, y: icon.midY - size.height / 2)
        case .right: CGPoint(x: icon.minX - gap - size.width, y: icon.midY - size.height / 2)
        }
        origin.x = max(display.minX + edge, min(origin.x, display.maxX - edge - size.width))
        origin.y = max(display.minY + edge, min(origin.y, display.maxY - edge - size.height))
        return CGRect(origin: origin, size: size)
    }

    /// The pointer is on the icon, on the panel, or on the way between them.
    static func isKept(_ point: CGPoint, icon: CGRect, panel: CGRect) -> Bool {
        if panel.insetBy(dx: -8, dy: -8).contains(point) || icon.insetBy(dx: -4, dy: -4).contains(point) { return true }
        let both = icon.union(panel)
        let across = CGRect(x: icon.minX - 10, y: both.minY, width: icon.width + 20, height: both.height)
        let along = CGRect(x: both.minX, y: icon.minY - 10, width: both.width, height: icon.height + 20)
        // Above or below the icon, or beside it.
        return (panel.maxY <= icon.minY && across.contains(point)) || ((panel.minX >= icon.maxX || panel.maxX <= icon.minX) && along.contains(point))
    }

    static let card = CGSize(width: 204, height: 160)
    static let row = CGSize(width: 280, height: 38)
    static let padding = 10.0

    /// As many pictures side by side as fit, or one title below the other.
    static func columns(_ count: Int, pictures: Bool, display: CGRect) -> Int {
        guard pictures else { return 1 }
        return max(1, min(count, Int((display.width * 0.8 - 2 * padding) / card.width)))
    }

    static func size(_ count: Int, pictures: Bool, display: CGRect) -> CGSize {
        let one = pictures ? card : row, columns = columns(count, pictures: pictures, display: display)
        let rows = (count + columns - 1) / columns
        return CGSize(width: Double(columns) * one.width + 2 * padding, height: min(Double(rows) * one.height + 2 * padding, display.height * 0.7))
    }
}
