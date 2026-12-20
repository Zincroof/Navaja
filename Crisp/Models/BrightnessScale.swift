import Foundation

/// One slider for all a display can show: extra dim, its own brightness, extra
/// brightness. A position runs from 0 (darkest) to 1 (brightest).
struct BrightnessScale: Equatable {
    struct Point: Equatable {
        /// 0...max, as the display's own brightness.
        var brightness: Double
        /// 0 (none) ... 1 (darkest), as ExtraDimMath.
        var dim: Double
    }

    let floor: Double
    let max: Double
    /// The slider's share below the display's own minimum: as wide as four key steps.
    let dimShare: Double

    init(max: Double, isBuiltin: Bool, extraDim: Bool) {
        self.max = Swift.max(100, max)
        floor = extraDim ? ExtraDimMath.floor(isBuiltin: isBuiltin) : 0
        dimShare = extraDim ? 4 / (4 + (self.max - floor) / BrightnessKeySteps.step) : 0
    }

    /// Where the display's own lowest and highest brightness sit, each only while the
    /// slider goes past it; otherwise it is simply the slider's end.
    var nativeMarks: [Double] {
        (dimShare > 0 ? [dimShare] : []) + (max > 100 ? [position(Point(brightness: 100, dim: 0))] : [])
    }

    func position(_ point: Point) -> Double {
        // Backlight off.
        if floor > 0, point.brightness < floor - 0.6 { return 0 }
        if point.dim > 0 { return dimShare * (1 - min(1, point.dim)) }
        return dimShare + (1 - dimShare) * min(1, Swift.max(0, (point.brightness - floor) / (max - floor)))
    }

    func point(at position: Double) -> Point {
        let position = min(1, Swift.max(0, position))
        if position < dimShare { return Point(brightness: floor, dim: 1 - position / dimShare) }
        return Point(brightness: floor + (position - dimShare) / (1 - dimShare) * (max - floor), dim: 0)
    }
}
