import AppKit
import Foundation

/// Offline WCAG 2.1 color contrast calculator with native screen eyedropper support.
/// Zero background cost, zero permissions.
@MainActor
final class ColorContrastService: ObservableObject {
    static let shared = ColorContrastService()

    struct Result: Sendable {
        let ratio: Double
        let aaNormal: Bool
        let aaLarge: Bool
        let aaaNormal: Bool
        let aaaLarge: Bool

        var formattedRatio: String {
            String(format: "%.2f:1", ratio)
        }
    }

    @Published var foregroundHex: String = "#111113"
    @Published var backgroundHex: String = "#FBFBFD"

    private init() {}

    var currentResult: Result? {
        guard let fg = Self.parseHex(foregroundHex),
              let bg = Self.parseHex(backgroundHex) else {
            return nil
        }
        return Self.evaluate(foreground: fg, background: bg)
    }

    func swap() {
        let old = foregroundHex
        foregroundHex = backgroundHex
        backgroundHex = old
    }

    func pickForeground() {
        NSColorSampler().show { [weak self] color in
            guard let color else { return }
            let hex = Self.hexString(from: color)
            Task { @MainActor in
                self?.foregroundHex = hex
            }
        }
    }

    func pickBackground() {
        NSColorSampler().show { [weak self] color in
            guard let color else { return }
            let hex = Self.hexString(from: color)
            Task { @MainActor in
                self?.backgroundHex = hex
            }
        }
    }

    nonisolated static func evaluate(foreground: (r: Double, g: Double, b: Double), background: (r: Double, g: Double, b: Double)) -> Result {
        let l1 = relativeLuminance(foreground)
        let l2 = relativeLuminance(background)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        let ratio = (lighter + 0.05) / (darker + 0.05)
        return Result(
            ratio: ratio,
            aaNormal: ratio >= 4.5,
            aaLarge: ratio >= 3.0,
            aaaNormal: ratio >= 7.0,
            aaaLarge: ratio >= 4.5
        )
    }

    nonisolated static func relativeLuminance(_ rgb: (r: Double, g: Double, b: Double)) -> Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(rgb.r) + 0.7152 * linearize(rgb.g) + 0.0722 * linearize(rgb.b)
    }

    nonisolated static func parseHex(_ raw: String) -> (r: Double, g: Double, b: Double)? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        let normalized: String
        if cleaned.count == 3 {
            normalized = cleaned.map { "\($0)\($0)" }.joined()
        } else {
            normalized = cleaned
        }
        guard normalized.count == 6,
              normalized.allSatisfy({ $0.isHexDigit }),
              let value = UInt64(normalized, radix: 16) else {
            return nil
        }
        return (
            r: Double((value >> 16) & 0xff) / 255.0,
            g: Double((value >> 8) & 0xff) / 255.0,
            b: Double(value & 0xff) / 255.0
        )
    }

    nonisolated static func nsColor(from hex: String) -> NSColor {
        guard let rgb = parseHex(hex) else { return .labelColor }
        return NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
    }

    nonisolated static func hexString(from color: NSColor) -> String {
        guard let srgb = color.usingColorSpace(.sRGB) else { return "#000000" }
        let r = Int((min(max(srgb.redComponent, 0), 1) * 255).rounded())
        let g = Int((min(max(srgb.greenComponent, 0), 1) * 255).rounded())
        let b = Int((min(max(srgb.blueComponent, 0), 1) * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
