import AppKit

enum MenuBarIcon {
    /// A template SF Symbol, centred on a canvas of even whole points, with a 2x bitmap
    /// and a 1x bitmap scaled down from it. The menu bar centres the canvas on a whole
    /// point, and the 2x bitmap puts the symbol at its exact centre (a half point is a
    /// whole pixel there). The menu bar of the screen without focus shows a copy drawn
    /// for the focused screen, so a 1x screen shows the 2x bitmap scaled down while the
    /// other screen has the focus, and its own 1x bitmap while it has it. Rendered on
    /// its own, the 1x bitmap put the symbol's edges on other pixels, so the icon moved
    /// or changed width whenever the focus changed screens; scaled down from the 2x one,
    /// it is the same picture as the copy.
    static func symbol(_ name: String, description: String) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: description),
              let big = bitmap(width: Int((symbol.size.width / 2).rounded(.up)) * 4,
                               height: Int((symbol.size.height / 2).rounded(.up)) * 4) else { return nil }
        let size = NSSize(width: big.pixelsWide / 2, height: big.pixelsHigh / 2)
        big.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: big)
        symbol.draw(in: NSRect(x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2,
                               width: symbol.size.width, height: symbol.size.height))
        NSGraphicsContext.restoreGraphicsState()

        guard let small = bitmap(width: Int(size.width), height: Int(size.height)),
              let src = big.bitmapData, let dst = small.bitmapData else { return nil }
        small.size = size
        for y in 0..<small.pixelsHigh {
            for x in 0..<small.pixelsWide {
                for c in 0..<4 {
                    // Rows 2y-1 and 2y: the copy sits half a pixel lower than an even split.
                    let sum = (0..<4).reduce(0) { sum, i in
                        let row = 2 * y + i / 2 - 1
                        return row < 0 ? sum : sum + Int(src[row * big.bytesPerRow + (2 * x + i % 2) * 4 + c])
                    }
                    dst[y * small.bytesPerRow + x * 4 + c] = UInt8(sum / 4)
                }
            }
        }
        let image = NSImage(size: size)
        image.addRepresentation(small)
        image.addRepresentation(big)
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }

    /// The Navaja 4-blade fanned pocketknife mark as a crisp monochrome macOS menu bar template icon.
    /// Uses the exact blade geometry from `scripts/icon.py` with cutout separators and pivot hole.
    static func navaja(description: String = "Navaja") -> NSImage? {
        let size = NSSize(width: 18, height: 18)
        guard let big = bitmap(width: 36, height: 36) else { return nil }
        big.size = size

        NSGraphicsContext.saveGraphicsState()
        if let gc = NSGraphicsContext(bitmapImageRep: big) {
            NSGraphicsContext.current = gc
            let ctx = gc.cgContext
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            // Flip to top-down coordinates matching scripts/icon.py (200x200 artboard).
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)

            // Fan bounds in 200-space: x in [34, 179] (w=145), y in [39, 157] (h=118), center (106.5, 98).
            let scale: CGFloat = 16.0 / 145.0
            ctx.translateBy(x: size.width / 2 - 106.5 * scale, y: size.height / 2 - 98.0 * scale)
            ctx.scaleBy(x: scale, y: scale)

            let pivotX: CGFloat = 62
            let pivotY: CGFloat = 138
            let length: CGFloat = 98
            let halfW: CGFloat = 18.5
            let angles: [CGFloat] = [-5, 26, 57, 88]

            func bladePath() -> CGPath {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: pivotX - halfW, y: pivotY))
                p.addLine(to: CGPoint(x: pivotX - halfW, y: pivotY - length + halfW))
                p.addArc(center: CGPoint(x: pivotX, y: pivotY - length + halfW),
                         radius: halfW, startAngle: .pi, endAngle: 0, clockwise: false)
                p.addLine(to: CGPoint(x: pivotX + halfW, y: pivotY))
                p.addArc(center: CGPoint(x: pivotX, y: pivotY),
                         radius: halfW, startAngle: 0, endAngle: .pi, clockwise: false)
                p.closeSubpath()
                return p
            }

            let blade = bladePath()
            for (index, deg) in angles.enumerated() {
                ctx.saveGState()
                ctx.translateBy(x: pivotX, y: pivotY)
                ctx.rotate(by: deg * .pi / 180.0)
                ctx.translateBy(x: -pivotX, y: -pivotY)

                // Clear cutout around overlapping blades so each blade stays distinct in monochrome.
                if index > 0 {
                    ctx.setBlendMode(.clear)
                    ctx.addPath(blade)
                    ctx.setLineWidth(11.0)
                    ctx.setLineJoin(.round)
                    ctx.strokePath()
                }

                ctx.setBlendMode(.normal)
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.addPath(blade)
                ctx.fillPath()
                ctx.restoreGState()
            }

            // Crisp pivot rivet cutout.
            ctx.setBlendMode(.clear)
            ctx.addEllipse(in: CGRect(x: pivotX - 8.5, y: pivotY - 8.5, width: 17, height: 17))
            ctx.fillPath()
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let small = bitmap(width: Int(size.width), height: Int(size.height)),
              let src = big.bitmapData, let dst = small.bitmapData else { return nil }
        small.size = size
        for y in 0..<small.pixelsHigh {
            for x in 0..<small.pixelsWide {
                for c in 0..<4 {
                    let sum = (0..<4).reduce(0) { sum, i in
                        let row = 2 * y + i / 2 - 1
                        return row < 0 ? sum : sum + Int(src[row * big.bytesPerRow + (2 * x + i % 2) * 4 + c])
                    }
                    dst[y * small.bytesPerRow + x * 4 + c] = UInt8(sum / 4)
                }
            }
        }
        let image = NSImage(size: size)
        image.addRepresentation(small)
        image.addRepresentation(big)
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }

    private static func bitmap(width: Int, height: Int) -> NSBitmapImageRep? {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                         bytesPerRow: 0, bitsPerPixel: 32)
    }
}
