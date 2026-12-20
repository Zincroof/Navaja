import CoreGraphics

/// Where a window shortcut puts the window, as a share of the screen's usable area.
/// Rects have their origin at the top left, as Accessibility does.
enum WindowPlacement: String, CaseIterable, Codable {
    case leftHalf, rightHalf, topHalf, bottomHalf
    case leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds
    case maximize, center

    /// nil keeps the window's size and only centres it.
    var unit: CGRect? {
        switch self {
        case .leftHalf: CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .leftThird: CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1)
        case .centerThird: CGRect(x: 1.0 / 3, y: 0, width: 1.0 / 3, height: 1)
        case .rightThird: CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1)
        case .leftTwoThirds: CGRect(x: 0, y: 0, width: 2.0 / 3, height: 1)
        case .rightTwoThirds: CGRect(x: 1.0 / 3, y: 0, width: 2.0 / 3, height: 1)
        case .maximize: CGRect(x: 0, y: 0, width: 1, height: 1)
        case .center: nil
        }
    }

    func frame(for window: CGRect, in area: CGRect, gap: CGFloat) -> CGRect {
        if let unit { return WindowLayout.frame(unit, in: area, gap: gap) }
        let size = CGSize(width: min(window.width, area.width), height: min(window.height, area.height))
        return CGRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(),
                      width: size.width, height: size.height)
    }
}

/// The zones a window dragged with Shift drops into.
enum ZoneLayout: String, CaseIterable, Codable {
    case halves, thirds, wideCenter, quarters, mainAndStack

    var zones: [CGRect] {
        switch self {
        case .halves: Self.columns([1, 1])
        case .thirds: Self.columns([1, 1, 1])
        case .wideCenter: Self.columns([1, 2, 1])
        case .quarters: [0, 0.5].flatMap { y in [0, 0.5].map { CGRect(x: $0, y: y, width: 0.5, height: 0.5) } }
        case .mainAndStack:
            [CGRect(x: 0, y: 0, width: 2.0 / 3, height: 1), CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 0.5),
             CGRect(x: 2.0 / 3, y: 0.5, width: 1.0 / 3, height: 0.5)]
        }
    }

    private static func columns(_ shares: [CGFloat]) -> [CGRect] {
        let total = shares.reduce(0, +)
        var x: CGFloat = 0
        return shares.map { share in
            defer { x += share / total }
            return CGRect(x: x, y: 0, width: share / total, height: 1)
        }
    }

    /// The zone under a point given as a share of the area, top left origin.
    func index(at point: CGPoint) -> Int? { zones.firstIndex { $0.contains(point) } }
}

enum WindowLayout {
    /// A unit rect in `area`, with the same gap at the edges and between neighbours.
    static func frame(_ unit: CGRect, in area: CGRect, gap: CGFloat) -> CGRect {
        let inner = area.insetBy(dx: gap / 2, dy: gap / 2)
        let left = (inner.minX + unit.minX * inner.width + gap / 2).rounded()
        let top = (inner.minY + unit.minY * inner.height + gap / 2).rounded()
        let right = (inner.minX + unit.maxX * inner.width - gap / 2).rounded()
        let bottom = (inner.minY + unit.maxY * inner.height - gap / 2).rounded()
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// The same place on another screen: position and size keep their share of the area.
    static func moved(_ window: CGRect, from: CGRect, to: CGRect) -> CGRect {
        guard from.width > 0, from.height > 0 else { return window }
        let width = min(to.width, window.width / from.width * to.width)
        let height = min(to.height, window.height / from.height * to.height)
        let x = to.minX + (window.minX - from.minX) / from.width * to.width
        let y = to.minY + (window.minY - from.minY) / from.height * to.height
        return CGRect(x: min(max(x, to.minX), to.maxX - width).rounded(), y: min(max(y, to.minY), to.maxY - height).rounded(),
                      width: width.rounded(), height: height.rounded())
    }

    /// AppKit counts up from the bottom of the first screen, Accessibility down from its top.
    static func flipped(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}
