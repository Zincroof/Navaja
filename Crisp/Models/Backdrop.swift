import CoreGraphics
import Foundation

/// What a screenshot is placed on when it is saved or copied.
struct Backdrop: Codable, Equatable {
    enum Style: String, Codable, CaseIterable, Identifiable {
        case none, ocean, sunset, mint, grape, gray, white, black
        var id: String { rawValue }

        /// From the top left to the bottom right, as red, green and blue.
        var colors: [[Double]] {
            switch self {
            case .none: []
            case .ocean: [[0.22, 0.55, 0.98], [0.16, 0.24, 0.72]]
            case .sunset: [[1, 0.67, 0.35], [0.91, 0.27, 0.45]]
            case .mint: [[0.55, 0.91, 0.72], [0.10, 0.60, 0.62]]
            case .grape: [[0.76, 0.52, 0.99], [0.36, 0.20, 0.72]]
            case .gray: [[0.90, 0.91, 0.93], [0.72, 0.74, 0.78]]
            case .white: [[1, 1, 1], [1, 1, 1]]
            case .black: [[0.12, 0.12, 0.13], [0.05, 0.05, 0.06]]
            }
        }
    }

    static let paddings = [0.05, 0.1, 0.16]

    var style = Style.none
    /// Compared with the shorter side of the picture.
    var padding = 0.1
    var isRounded = true
    var hasShadow = true

    var checked: Backdrop {
        var backdrop = self
        if !Self.paddings.contains(padding) { backdrop.padding = 0.1 }
        return backdrop
    }

    func margin(_ size: CGSize) -> Double { style == .none ? 0 : (min(size.width, size.height) * padding).rounded() }
    func radius(_ size: CGSize) -> Double { style == .none || !isRounded ? 0 : min(size.width, size.height) * 0.022 }

    /// The picture on its background. The picture alone if there is none.
    func draw(_ picture: CGImage) -> CGImage? {
        guard style != .none else { return picture }
        let size = CGSize(width: picture.width, height: picture.height), margin = margin(size), radius = radius(size)
        let all = CGSize(width: size.width + 2 * margin, height: size.height + 2 * margin), space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: Int(all.width), height: Int(all.height), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: space, colors: style.colors.map { CGColor(srgbRed: $0[0], green: $0[1], blue: $0[2], alpha: 1) } as CFArray, locations: nil) else { return nil }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: all.height), end: CGPoint(x: all.width, y: 0), options: [])
        let place = CGRect(origin: CGPoint(x: margin, y: margin), size: size), shape = CGPath(roundedRect: place, cornerWidth: radius, cornerHeight: radius, transform: nil)
        if hasShadow {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -margin * 0.12), blur: margin * 0.4, color: CGColor(gray: 0, alpha: 0.45))
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.addPath(shape)
            context.fillPath()
            context.restoreGState()
            // Under see-through parts of the picture there is the background, not the shadow's shape.
            context.saveGState()
            context.addPath(shape)
            context.clip()
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: all.height), end: CGPoint(x: all.width, y: 0), options: [])
            context.restoreGState()
        }
        context.addPath(shape)
        context.clip()
        context.draw(picture, in: place)
        return context.makeImage()
    }
}
