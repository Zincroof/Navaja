import Foundation

/// How a wheel mouse scrolls. Trackpads are never touched.
struct ScrollSettings: Codable, Equatable {
    var reversed = false
    var smooth = false
    /// 0...1, how long a notch glides.
    var glide = 0.45
    /// Times the usual distance.
    var distance = 1.0

    /// Every notch scrolls `lines`, however fast the wheel turns.
    var even = false
    var lines = 3
    /// Held down, the wheel scrolls sideways.
    var sidewaysKey = SidewaysKey.none

    enum SidewaysKey: String, Codable, CaseIterable { case none, control, option, command }

    static let distanceRange = 0.3...3.0
    static let linesRange = 1...10
    var isActive: Bool { reversed || smooth || even || sidewaysKey != .none }
}

extension ScrollSettings {
    /// Settings saved by an older version lack the newer values.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        reversed = try saved.decodeIfPresent(Bool.self, forKey: .reversed) ?? reversed
        smooth = try saved.decodeIfPresent(Bool.self, forKey: .smooth) ?? smooth
        glide = try saved.decodeIfPresent(Double.self, forKey: .glide) ?? glide
        distance = try saved.decodeIfPresent(Double.self, forKey: .distance) ?? distance
        even = try saved.decodeIfPresent(Bool.self, forKey: .even) ?? even
        lines = try saved.decodeIfPresent(Int.self, forKey: .lines) ?? lines
        sidewaysKey = try saved.decodeIfPresent(SidewaysKey.self, forKey: .sidewaysKey) ?? sidewaysKey
    }
}

/// What one turn of the wheel reports for one direction, in the three ways macOS counts it.
struct WheelStep: Equatable {
    var lines: Int64 = 0
    var points: Int64 = 0
    var exact = 0.0

    var isZero: Bool { lines == 0 && points == 0 && exact == 0 }
    private var isNegative: Bool { points != 0 ? points < 0 : lines != 0 ? lines < 0 : exact < 0 }

    private func plus(_ other: Self) -> Self {
        Self(lines: lines + other.lines, points: points + other.points, exact: exact + other.exact)
    }

    private func changed(by settings: ScrollSettings) -> Self {
        guard !isZero else { return self }
        if settings.even {
            let lines = Int64(settings.lines) * (isNegative != settings.reversed ? -1 : 1)
            return Self(lines: lines, points: lines * 10, exact: Double(lines))
        }
        return settings.reversed ? Self(lines: -lines, points: -points, exact: -exact) : self
    }

    /// Direction and distance first, then sideways while its key is held.
    static func turned(down: Self, across: Self, by settings: ScrollSettings, sideways: Bool) -> (down: Self, across: Self) {
        let down = down.changed(by: settings), across = across.changed(by: settings)
        return sideways ? (Self(), across.plus(down)) : (down, across)
    }
}

/// Spreads the distance of wheel notches over time, and keeps all of it.
/// From SmoothWheel (MIT, see ACKNOWLEDGMENTS.md).
struct ScrollSmoother {
    private(set) var remaining = 0.0
    private var carry = 0.0
    private var velocity = 0.0
    private var landingTime = 0.0

    mutating func reset() { self = ScrollSmoother() }

    mutating func add(_ distance: Double) {
        guard distance.isFinite, distance != 0 else { return }
        if remaining * distance < 0 { reset() }
        landingTime = 0
        let starting = remaining == 0
        remaining = min(2400, max(-2400, remaining + distance))
        if starting { velocity = remaining * 4 }
    }

    /// Whole pixels to scroll now; what is left of a pixel goes into the next step.
    mutating func step(seconds: Double, glide: Double) -> Int32 {
        guard remaining != 0, seconds > 0, seconds.isFinite else { return 0 }
        let dt = min(seconds, 1 / 30)
        // The last three pixels land at a steady pace, not ever slower.
        if landingTime == 0, abs(remaining) <= 3 { landingTime = 0.06 }
        if landingTime > 0 {
            let amount = remaining * min(1, dt / landingTime)
            velocity = remaining / landingTime
            remaining -= amount
            carry += amount
            landingTime = max(0, landingTime - dt)
            if landingTime < 0.0000001 { return finish() }
            return takeWholePixels()
        }
        let omega = 2 / (0.035 + min(1, max(0, glide)) * 0.18)
        let decay = exp(-omega * dt)
        let term = omega * remaining - velocity
        let next = (remaining + term * dt) * decay
        velocity = (velocity + omega * term * dt) * decay
        carry += remaining - next
        remaining = next
        return abs(remaining) < 0.5 ? finish() : takeWholePixels()
    }

    private mutating func finish() -> Int32 {
        let pixels = (carry + remaining).rounded()
        reset()
        return Int32(pixels)
    }

    private mutating func takeWholePixels() -> Int32 {
        let pixels = carry.rounded(.towardZero)
        carry -= pixels
        return Int32(pixels)
    }
}
