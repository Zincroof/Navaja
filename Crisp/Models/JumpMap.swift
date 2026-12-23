import CoreGraphics

/// All displays drawn small, as they are arranged. A place on the map stands for a place on a display.
/// Both count from the top left.
struct JumpMap: Equatable {
    static let margin = 14.0

    /// From left to right, then from top to bottom.
    let displays: [CGRect]
    let scale: Double
    let size: CGSize
    private let origin: CGPoint

    /// Nil without a display.
    init?(displays: [CGRect], fitting most: CGSize) {
        let displays = displays.filter { $0.width > 0 && $0.height > 0 }
            .sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
        guard let first = displays.first else { return nil }
        let all = displays.dropFirst().reduce(first) { $0.union($1) }
        self.displays = displays
        scale = min((most.width - 2 * Self.margin) / all.width, (most.height - 2 * Self.margin) / all.height)
        size = CGSize(width: all.width * scale + 2 * Self.margin, height: all.height * scale + 2 * Self.margin)
        origin = all.origin
    }

    func place(of rect: CGRect) -> CGRect {
        CGRect(x: (rect.minX - origin.x) * scale + Self.margin, y: (rect.minY - origin.y) * scale + Self.margin,
               width: rect.width * scale, height: rect.height * scale)
    }

    func place(of point: CGPoint) -> CGPoint { place(of: CGRect(origin: point, size: .zero)).origin }

    /// The place a click on the map means: on the display there, or on the nearest one.
    func target(of click: CGPoint) -> CGPoint {
        let point = CGPoint(x: (click.x - Self.margin) / scale + origin.x, y: (click.y - Self.margin) / scale + origin.y)
        // The far edges belong to the next display.
        let nearest = displays.map { CGPoint(x: min(max(point.x, $0.minX), $0.maxX - 1), y: min(max(point.y, $0.minY), $0.maxY - 1)) }
        return nearest.min { hypot($0.x - point.x, $0.y - point.y) < hypot($1.x - point.x, $1.y - point.y) } ?? point
    }

    /// The middle of a display, by its number on the map, from 1.
    func center(ofDisplay number: Int) -> CGPoint? {
        displays.indices.contains(number - 1) ? CGPoint(x: displays[number - 1].midX, y: displays[number - 1].midY) : nil
    }
}
