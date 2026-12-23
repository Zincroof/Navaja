import CoreGraphics

/// Where a window goes when it is dropped at an edge of a display. Everything counts from the top left.
enum EdgeSnap {
    /// As a share of the display's usable area. Nil away from the edges, and at an edge where another display begins.
    static func zone(at point: CGPoint, on display: CGRect, others: [CGRect]) -> CGRect? {
        let reach = 3.0
        func isOpen(_ x: Double, _ y: Double) -> Bool { !others.contains { $0.contains(CGPoint(x: x, y: y)) } }
        let x = (point.x - display.minX) / display.width, y = (point.y - display.minY) / display.height
        let left = point.x < display.minX + reach && isOpen(display.minX - 5, point.y)
        let right = point.x >= display.maxX - reach && isOpen(display.maxX + 5, point.y)
        if left || right {
            let half = left ? 0 : 0.5
            if y < 0.15 { return CGRect(x: half, y: 0, width: 0.5, height: 0.5) }
            if y > 0.85 { return CGRect(x: half, y: 0.5, width: 0.5, height: 0.5) }
            return CGRect(x: half, y: 0, width: 0.5, height: 1)
        }
        if point.y < display.minY + reach, isOpen(point.x, display.minY - 5) { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        if point.y >= display.maxY - reach, isOpen(point.x, display.maxY + 5) {
            return CGRect(x: Double(min(2, max(0, Int(x * 3)))) / 3, y: 0, width: 1.0 / 3, height: 1)
        }
        return nil
    }
}

/// Moving or resizing a window by any part of it.
struct WindowDrag: Equatable {
    enum Action: Equatable { case move, resize }
    static let smallest = CGSize(width: 120, height: 80)

    let action: Action
    let frame: CGRect
    let start: CGPoint

    /// Resizing pulls the corner nearest to where the drag began. The opposite one stays.
    var pullsLeft: Bool { start.x < frame.midX }
    var pullsTop: Bool { start.y < frame.midY }

    func frame(at point: CGPoint) -> CGRect {
        let dx = point.x - start.x, dy = point.y - start.y
        guard action == .resize else { return frame.offsetBy(dx: dx, dy: dy) }
        let size = CGSize(width: max(Self.smallest.width, frame.width + (pullsLeft ? -dx : dx)),
                          height: max(Self.smallest.height, frame.height + (pullsTop ? -dy : dy)))
        return CGRect(origin: origin(for: size), size: size)
    }

    /// An app may take another size than asked for. The opposite corner still stays.
    func origin(for size: CGSize) -> CGPoint {
        guard action == .resize else { return frame.origin }
        return CGPoint(x: pullsLeft ? frame.maxX - size.width : frame.minX, y: pullsTop ? frame.maxY - size.height : frame.minY)
    }
}
