import Foundation

/// The stops the keyboard light moves between. Regular stops are macOS's own
/// sixteen; below them sit levels macOS accepts but never offers.
enum KeyboardLightScale {
    enum Stop: Equatable {
        case off
        /// Below the steady floor: held by fading between off and the floor, at
        /// this fraction of it. May pulse, and costs a few wakeups a second.
        case fade(Double)
        /// Below macOS's lowest step, held by the hardware with no timers.
        case night(Float)
        case regular(Float)

        /// Not reachable with macOS's own controls, so the app has to own it.
        var isBelowMinimum: Bool {
            switch self {
            case .fade, .night: return true
            case .off, .regular: return false
            }
        }

        /// The brightness requested from macOS. A fade's is its upper endpoint.
        var request: Float {
            switch self {
            case .off: return 0
            case .fade: return KeyboardLightScale.floorRequest
            case .night(let value), .regular(let value): return value
            }
        }
    }

    static let lowestRegular: Float = 1.0 / 16
    /// The smallest nonzero request: level 0.101 as CoreBrightness reports it.
    static let floorRequest: Float = 0.0001

    /// Even ratio steps (about x0.75) in the level CoreBrightness reports, which on
    /// a 16" M1 Pro is 0.1 + 14.56 x request: 1.01 at the lowest regular step, 0.1 at
    /// the floor. Evenly spaced requests would bunch nearly all the change in one step.
    private static let night: [Float] = [floorRequest, 0.00137, 0.00412, 0.00824, 0.0137, 0.0206, 0.0309, 0.0446]
    private static let fades: [Double] = [0.10, 0.25, 0.50]

    static func stops(extraDim: Bool, deepest: Bool) -> [Stop] {
        var stops: [Stop] = [.off]
        if extraDim {
            if deepest { stops += fades.map(Stop.fade) }
            stops += night.map(Stop.night)
        }
        return stops + (1...16).map { .regular(Float($0) / 16) }
    }

    /// Where macOS's own lowest step sits along the stops, 0...1, while there are levels below it.
    static func nativeMarks(in stops: [Stop]) -> [Double] {
        guard stops.contains(where: \.isBelowMinimum),
              let lowest = stops.firstIndex(of: .regular(lowestRegular)) else { return [] }
        return [Double(lowest) / Double(stops.count - 1)]
    }

    /// The stop closest to a brightness macOS reports. Never a fade: those are only
    /// ever entered on purpose.
    static func nearestIndex(to brightness: Float, in stops: [Stop]) -> Int {
        guard brightness.isFinite, brightness > 0 else { return 0 }
        let steady = stops.indices.filter {
            switch stops[$0] {
            case .night, .regular: return true
            case .off, .fade: return false
            }
        }
        return steady.min { abs(stops[$0].request - brightness) < abs(stops[$1].request - brightness) } ?? 0
    }

    /// Whether a read-back is the level that was asked for.
    static func matches(_ actual: Float, _ target: Float) -> Bool {
        actual.isFinite && abs(actual - target) <= max(0.00001, target * 0.02)
    }
}

/// The fade pattern that holds a level below the steady floor: long ramps between off
/// and the floor, turned around just either side of the wanted fraction.
/// Adapted from Nighty Keyboard's DeepDimmingSession (MIT, see ACKNOWLEDGMENTS.md).
/// The fractions are modelled from the ramp, not measured light.
struct KeyboardFadePlan {
    struct Command: Equatable {
        let target: Float
        let milliseconds: Int
        /// Seconds until the next command is due.
        let next: TimeInterval
    }

    let center: Double
    private var halfWidth: Double { max(0.0006, center * 0.003) }
    private var rising = false
    private var from = 0.0
    private var started: TimeInterval = 0
    private var duration: TimeInterval = 0

    init(center: Double) { self.center = center }

    func value(at now: TimeInterval) -> Double {
        guard duration > 0 else { return from }
        let progress = min(1, max(0, (now - started) / duration))
        return from + ((rising ? 1 : 0) - from) * progress
    }

    /// The first command, from fully off.
    mutating func begin(at now: TimeInterval) -> Command {
        from = 0; duration = 0; started = now
        return ramp(up: true, at: now, settling: true)
    }

    /// Turns the ramp around. nil when a timer came so late that the light has left
    /// the band; the caller goes back to off and begins again.
    mutating func turn(at now: TimeInterval) -> Command? {
        guard abs(value(at: now) - center) <= max(halfWidth * 4, center * 0.1) else { return nil }
        return ramp(up: !rising, at: now, settling: false)
    }

    private mutating func ramp(up: Bool, at now: TimeInterval, settling: Bool) -> Command {
        let current = value(at: now)
        let end: Double = up ? 1 : 0
        let boundary = up ? center + halfWidth : center - halfWidth
        let toBoundary = max(0.000001, abs(boundary - current)), toEnd = max(0.000001, abs(end - current))
        let wanted = settling
            ? 0.35 * toEnd / toBoundary                                  // reach the band in 350 ms
            : max(10, 0.2 * max(center, 1 - center) / (2 * halfWidth))   // then turn about every 200 ms
        let ms = Int((min(60, max(0.1, wanted)) * 1000).rounded(.up))
        from = current; rising = up; started = now; duration = Double(ms) / 1000
        return Command(target: up ? KeyboardLightScale.floorRequest : 0, milliseconds: ms,
                       next: max(0.1, duration * toBoundary / toEnd))
    }
}
