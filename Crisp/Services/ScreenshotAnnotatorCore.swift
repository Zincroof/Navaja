import CoreGraphics
import Foundation

/// Pure Foundation + CoreGraphics model and renderer for Quick Screenshot & Annotate.
/// All coordinates are normalized (`0...1`) in top-left image space so previews and
/// full Retina exports match pixel-for-pixel.
enum ScreenshotAnnotatorCore {
    enum Tool: String, CaseIterable, Identifiable, Sendable {
        case arrow
        case rectangle
        case ellipse
        case highlight
        case pen
        case redact

        var id: String { rawValue }

        var title: String {
            switch self {
            case .arrow: String(localized: "Arrow")
            case .rectangle: String(localized: "Rectangle")
            case .ellipse: String(localized: "Ellipse")
            case .highlight: String(localized: "Highlight")
            case .pen: String(localized: "Pen")
            case .redact: String(localized: "Redact")
            }
        }

        var symbol: String {
            switch self {
            case .arrow: "arrow.up.right"
            case .rectangle: "rectangle"
            case .ellipse: "circle"
            case .highlight: "highlighter"
            case .pen: "pencil.tip"
            case .redact: "eye.slash.fill"
            }
        }
    }

    struct RGBAColor: Equatable, Hashable, Sendable {
        let r: Double
        let g: Double
        let b: Double
        let a: Double

        var cgColor: CGColor {
            CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        }

        static let red = RGBAColor(r: 0.94, g: 0.25, b: 0.24, a: 1)
        static let orange = RGBAColor(r: 0.98, g: 0.52, b: 0.14, a: 1)
        static let yellow = RGBAColor(r: 0.98, g: 0.80, b: 0.15, a: 1)
        static let green = RGBAColor(r: 0.18, g: 0.78, b: 0.35, a: 1)
        static let blue = RGBAColor(r: 0.12, g: 0.52, b: 0.98, a: 1)
        static let white = RGBAColor(r: 1, g: 1, b: 1, a: 1)
        static let black = RGBAColor(r: 0.08, g: 0.08, b: 0.10, a: 1)

        static let palette: [RGBAColor] = [.red, .orange, .yellow, .green, .blue, .white, .black]
    }

    struct Annotation: Identifiable, Equatable, Sendable {
        let id: UUID
        var tool: Tool
        var color: RGBAColor
        var lineWidth: Double
        var start: CGPoint
        var end: CGPoint
        var points: [CGPoint]

        init(
            id: UUID = UUID(),
            tool: Tool,
            color: RGBAColor,
            lineWidth: Double = 3.0,
            start: CGPoint,
            end: CGPoint,
            points: [CGPoint] = []
        ) {
            self.id = id
            self.tool = tool
            self.color = color
            self.lineWidth = lineWidth
            self.start = start
            self.end = end
            self.points = points
        }
    }

    /// Clamps a point to normalized `0...1` coordinates.
    static func clampUnit(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 0), 1),
            y: min(max(point.y, 0), 1)
        )
    }

    /// Returns a normalized non-negative `CGRect` spanning `start` and `end`.
    static func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        let a = clampUnit(start)
        let b = clampUnit(end)
        return CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(b.x - a.x),
            height: abs(b.y - a.y)
        )
    }

    /// Generates a deterministic PNG filename for saving a capture.
    static func exportFilename(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return "Navaja-Shot-\(formatter.string(from: date)).png"
    }

    /// Computes a consistent stroke scale factor relative to image dimensions
    /// so SwiftUI preview and full-resolution CoreGraphics export match proportionally.
    static func strokeScale(width: CGFloat, height: CGFloat) -> CGFloat {
        // A long scrolling screenshot is measured by its width.
        max(max(width, min(height, width * 2.5)) / 900.0, 0.5)
    }

    /// Renders `annotations` onto a copy of `image` at its full native pixel resolution.
    static func render(image: CGImage, annotations: [Annotation]) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.draw(image, in: bounds)

        // Flip to top-left origin to match SwiftUI preview coordinates.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        let scale = strokeScale(width: CGFloat(width), height: CGFloat(height))
        for item in annotations {
            draw(item, in: context, width: CGFloat(width), height: CGFloat(height), strokeScale: scale)
        }
        return context.makeImage()
    }

    private static func draw(
        _ item: Annotation,
        in ctx: CGContext,
        width: CGFloat,
        height: CGFloat,
        strokeScale: CGFloat
    ) {
        ctx.saveGState()
        let lineW = max(CGFloat(item.lineWidth) * strokeScale, 1.5)
        ctx.setLineWidth(lineW)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let p1 = CGPoint(x: item.start.x * width, y: item.start.y * height)
        let p2 = CGPoint(x: item.end.x * width, y: item.end.y * height)
        let normRect = normalizedRect(from: item.start, to: item.end)
        let rect = CGRect(
            x: normRect.origin.x * width,
            y: normRect.origin.y * height,
            width: normRect.size.width * width,
            height: normRect.size.height * height
        )

        switch item.tool {
        case .rectangle:
            ctx.setStrokeColor(item.color.cgColor)
            ctx.stroke(rect)

        case .ellipse:
            ctx.setStrokeColor(item.color.cgColor)
            ctx.strokeEllipse(in: rect)

        case .highlight:
            let translucent = RGBAColor(r: item.color.r, g: item.color.g, b: item.color.b, a: 0.32)
            ctx.setFillColor(translucent.cgColor)
            ctx.fill(rect)

        case .redact:
            // Solid opaque matte block so sensitive data cannot be reconstructed.
            ctx.setFillColor(RGBAColor.black.cgColor)
            ctx.fill(rect)

        case .arrow:
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setFillColor(item.color.cgColor)
            ctx.move(to: p1)
            ctx.addLine(to: p2)
            ctx.strokePath()

            let dx = p2.x - p1.x
            let dy = p2.y - p1.y
            let length = hypot(dx, dy)
            guard length > 2 else { break }
            let angle = atan2(dy, dx)
            let headLength = min(max(lineW * 4.5, 14), max(length * 0.45, 14))
            let spread: CGFloat = .pi / 6.5

            let tip = p2
            let left = CGPoint(
                x: tip.x - headLength * cos(angle - spread),
                y: tip.y - headLength * sin(angle - spread)
            )
            let right = CGPoint(
                x: tip.x - headLength * cos(angle + spread),
                y: tip.y - headLength * sin(angle + spread)
            )
            ctx.move(to: tip)
            ctx.addLine(to: left)
            ctx.addLine(to: right)
            ctx.closePath()
            ctx.fillPath()

        case .pen:
            ctx.setStrokeColor(item.color.cgColor)
            guard let first = item.points.first else { break }
            ctx.move(to: CGPoint(x: first.x * width, y: first.y * height))
            for pt in item.points.dropFirst() {
                ctx.addLine(to: CGPoint(x: pt.x * width, y: pt.y * height))
            }
            ctx.strokePath()
        }

        ctx.restoreGState()
    }
}
