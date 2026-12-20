import Foundation

/// The range below a display's lowest visible brightness, drawn by ExtraDimService
/// as a black overlay. A level runs 0 (no overlay) to 1 (darkest).
enum ExtraDimMath {
    /// With the usual sixteen key steps; finer steps have more.
    static let stops = 8.0
    /// Never opaque: at level 1 the screen must still be readable enough to undo it.
    /// The overlay blends in encoded space, so 0.85 leaves about 1.5% of the light.
    static let maxAlpha = 0.85

    static func alpha(level: Double) -> Double { min(1, max(0, level)) * maxAlpha }

    /// Lowest lit brightness, in slider percent. A MacBook panel goes from its lowest
    /// step straight to backlight off (measured: requests between 0 and 1/16 read back
    /// as 1/16, and 0 reads as no light), so its range starts at that step.
    static func floor(isBuiltin: Bool) -> Double { isBuiltin ? BrightnessKeySteps.step : 0 }

    static func isAtFloor(brightness: Double, isBuiltin: Bool) -> Bool {
        let floor = floor(isBuiltin: isBuiltin)
        return brightness <= floor + 0.6 && (!isBuiltin || brightness >= floor - 0.6)
    }

    /// The level after a brightness key press, or nil when the press belongs to the
    /// display's own brightness. The ladder on a MacBook is: steps, lowest step,
    /// extra dim 1...8, backlight off; externals stop at the darkest level.
    static func next(level: Double, up: Bool, brightness: Double, isBuiltin: Bool,
                     stops keyStops: Double = BrightnessKeySteps.stops) -> Double? {
        let stops = stops * keyStops / BrightnessKeySteps.stops
        guard isAtFloor(brightness: brightness, isBuiltin: isBuiltin) else { return nil }
        if up { return level > 0.001 ? max(0, ((level * stops).rounded(.up) - 1) / stops) : nil }
        if level >= 0.999 { return isBuiltin ? nil : 1 }
        return min(1, ((level * stops).rounded(.down) + 1) / stops)
    }
}
