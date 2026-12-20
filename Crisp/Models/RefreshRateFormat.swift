import Foundation

/// Refresh-rate label formatter, extracted for headless XCTest. Matches System Settings:
/// 0 renders as `60Hz` (the display-default contract), whole rates render clean, and
/// NTSC fractional rates keep two decimals (`59.94Hz`) so they don't collapse together.
enum RefreshRateFormat {
    static func label(_ refreshRate: Double) -> String {
        // 0 is an external's default timing (see the type doc above).
        guard refreshRate > 0 else { return "60Hz" }
        let rounded = refreshRate.rounded()
        if abs(refreshRate - rounded) < 0.01 { return "\(Int(rounded))Hz" }
        return String(format: "%.2fHz", refreshRate)
    }

    /// A MacBook panel's 120Hz is variable and sold as ProMotion: "120Hz (ProMotion)".
    static func label(_ refreshRate: Double, isBuiltin: Bool) -> String {
        let plain = label(refreshRate)
        return isBuiltin && Int(refreshRate.rounded()) >= 120 ? "\(plain) (ProMotion)" : plain
    }
}
