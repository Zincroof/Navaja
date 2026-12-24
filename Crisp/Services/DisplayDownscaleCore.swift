import Foundation

/// Pure Foundation helper for KDE-style fractional downscaling (< 100%) on external macOS displays
/// via MirroredModeService's hidden HiDPI CGVirtualDisplay.
enum DisplayDownscaleCore {
    /// WindowServer's safe upper ceiling for 2x HiDPI virtual backing pixels.
    static let maxBackingWidth = 7680
    static let maxBackingHeight = 4320

    static let supportedPercents: [Int] = [100, 90, 85, 75, 67]

    struct PresetOption: Equatable, Identifiable, Sendable {
        let percent: Int
        let width: Int
        let height: Int

        var id: Int { percent }
        var isNative: Bool { percent == 100 }

        var title: String {
            isNative ? "100% (Native)" : "\(percent)%"
        }

        var resolutionLabel: String {
            "\(width)×\(height)"
        }

        var detailLabel: String {
            switch percent {
            case 100: String(localized: "Native 1:1 pixels")
            case 90: String(localized: "Subtle extra room")
            case 85: String(localized: "Best for 1080p")
            case 75: String(localized: "More workspace")
            case 67: String(localized: "Very compact")
            default: String(localized: "Scaled workspace")
            }
        }
    }

    /// Rounds down/nearest to an even integer so CoreGraphics & encoders accept the mode cleanly.
    static func roundToEven(_ value: Double) -> Int {
        let rounded = Int((value / 2.0).rounded()) * 2
        return max(rounded, 2)
    }

    /// Computes the virtual logical resolution matching the display's aspect ratio for a scale < 100%.
    /// Example: 1920×1080 at 75% → 2560×1440.
    static func scaledSize(nativeWidth: Int, nativeHeight: Int, scalePercent: Int) -> (width: Int, height: Int) {
        guard nativeWidth > 0, nativeHeight > 0 else { return (0, 0) }
        guard scalePercent > 0, scalePercent < 100 else { return (nativeWidth, nativeHeight) }
        let factor = 100.0 / Double(scalePercent)
        return (
            width: roundToEven(Double(nativeWidth) * factor),
            height: roundToEven(Double(nativeHeight) * factor)
        )
    }

    /// Returns true if the 2x HiDPI backing framebuffer fits inside WindowServer's safe ceiling.
    static func fitsBackingLimit(width: Int, height: Int) -> Bool {
        width > 0 && height > 0
            && width * 2 <= maxBackingWidth
            && height * 2 <= maxBackingHeight
    }

    /// Returns available downscale presets for a physical external display.
    static func presets(nativeWidth: Int, nativeHeight: Int) -> [PresetOption] {
        guard nativeWidth > 0, nativeHeight > 0 else { return [] }
        return supportedPercents.compactMap { percent in
            let size = scaledSize(nativeWidth: nativeWidth, nativeHeight: nativeHeight, scalePercent: percent)
            if percent < 100 && !fitsBackingLimit(width: size.width, height: size.height) {
                return nil
            }
            return PresetOption(percent: percent, width: size.width, height: size.height)
        }
    }

    /// Non-native stops to pre-register on the mirror virtual display so switching presets is instant.
    static func virtualStops(nativeWidth: Int, nativeHeight: Int) -> [(width: Int, height: Int)] {
        presets(nativeWidth: nativeWidth, nativeHeight: nativeHeight)
            .filter { !$0.isNative }
            .map { (width: $0.width, height: $0.height) }
    }

    /// Finds the closest matching preset percent for an active virtual logical width/height.
    static func matchingPercent(nativeWidth: Int, nativeHeight: Int, logicalWidth: Int, logicalHeight: Int) -> Int? {
        presets(nativeWidth: nativeWidth, nativeHeight: nativeHeight)
            .first(where: { $0.width == logicalWidth && $0.height == logicalHeight })?
            .percent
    }

    static func statusSummary(externalCount: Int, activeCount: Int) -> String {
        guard externalCount > 0 else {
            return String(localized: "Connect an external monitor to use this")
        }
        if activeCount == 0 {
            return String(localized: "Make everything smaller so more fits on an external monitor")
        }
        return activeCount == 1 ? String(localized: "On for 1 external display") : String(localized: "On for \(activeCount) external displays")
    }
}
