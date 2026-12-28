import Foundation

/// Pure configuration and circadian daylight curve math for Windowless-Room Skylight.
/// Models a smooth solar arc between wake and wind-down hours so a windowless room
/// feels naturally paced across the day without jarring jumps.
struct SkylightConfig: Codable, Equatable, Sendable {
    var isEnabled: Bool = false
    /// Start of the morning ramp in hours from midnight (e.g., 7.0 = 7:00 AM).
    var wakeHour: Double = 7.0
    /// End of the evening wind-down in hours from midnight (e.g., 22.0 = 10:00 PM).
    var windDownHour: Double = 22.0
    /// Brightness percentage at solar noon (40...100).
    var peakBrightness: Double = 85.0
    /// Brightness percentage at night / late wind-down (15...70).
    var nightBrightness: Double = 35.0
    /// Color temperature at midday peak in Kelvin (5000...6500).
    var peakKelvin: Double = 6500.0
    /// Color temperature at night in Kelvin (2400...4500).
    var nightKelvin: Double = 3000.0
    var adjustBrightness: Bool = true
    var adjustWarmth: Bool = true

    var clampedWakeHour: Double { min(11.0, max(4.0, wakeHour)) }
    var clampedWindDownHour: Double { min(23.5, max(clampedWakeHour + 6.0, windDownHour)) }
    var clampedPeakBrightness: Double { min(100.0, max(40.0, peakBrightness)) }
    var clampedNightBrightness: Double { min(clampedPeakBrightness - 5.0, max(15.0, nightBrightness)) }
    var clampedPeakKelvin: Double { min(6500.0, max(5000.0, peakKelvin)) }
    var clampedNightKelvin: Double { min(4500.0, max(2400.0, nightKelvin)) }
}

struct SkylightSample: Equatable, Sendable {
    enum Phase: String, Sendable {
        case night = "Night"
        case dawn = "Morning Ramp"
        case midday = "Daylight Peak"
        case golden = "Golden Afternoon"
        case twilight = "Evening Wind-Down"
    }

    let hour: Double
    /// 0.0 (deep night) ... 1.0 (solar noon peak).
    let elevation: Double
    let brightnessPercent: Double
    let kelvin: Double
    let phase: Phase
}

enum SkylightCore {
    /// Evaluates the circadian brightness and color-temperature curve at `hourOfDay` (`0..<24`).
    static func sample(at hourOfDay: Double, config: SkylightConfig) -> SkylightSample {
        let hour = ((hourOfDay.truncatingRemainder(dividingBy: 24.0)) + 24.0).truncatingRemainder(dividingBy: 24.0)
        let wake = config.clampedWakeHour
        let windDown = config.clampedWindDownHour
        let span = max(1.0, windDown - wake)

        let elevation: Double
        let phase: SkylightSample.Phase

        if hour <= wake || hour >= windDown {
            elevation = 0.0
            phase = .night
        } else {
            // Smooth raised-sine solar arc: 0 at wake, 1 at solar midpoint, 0 at windDown.
            // Exponent 0.85 widens the comfortable midday daylight plateau slightly.
            let progress = (hour - wake) / span
            let raw = sin(.pi * progress)
            elevation = pow(max(0.0, raw), 0.85)

            if progress < 0.22 {
                phase = .dawn
            } else if progress < 0.62 {
                phase = .midday
            } else if progress < 0.84 {
                phase = .golden
            } else {
                phase = .twilight
            }
        }

        let minB = config.clampedNightBrightness
        let maxB = config.clampedPeakBrightness
        let brightness = (minB + (maxB - minB) * elevation).rounded()

        let minK = config.clampedNightKelvin
        let maxK = config.clampedPeakKelvin
        let kelvin = ((minK + (maxK - minK) * elevation) / 50.0).rounded() * 50.0

        return SkylightSample(
            hour: hour,
            elevation: elevation,
            brightnessPercent: brightness,
            kelvin: kelvin,
            phase: phase
        )
    }

    /// Converts a `Date` to fractional local hours in `0..<24`.
    static func hourOfDay(for date: Date, calendar: Calendar = .current) -> Double {
        let comps = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(comps.hour ?? 0) + Double(comps.minute ?? 0) / 60.0 + Double(comps.second ?? 0) / 3600.0
    }

    /// Applies an optional battery-mode brightness ceiling to the built-in display target.
    static func effectiveBrightness(
        targetPercent: Double,
        isBuiltin: Bool,
        batteryCapPercent: Double?
    ) -> Double {
        let clamped = min(100.0, max(5.0, targetPercent))
        guard isBuiltin, let cap = batteryCapPercent else { return clamped }
        return min(clamped, max(5.0, cap))
    }

    /// Generates 49 evenly spaced samples across `0...24` hours for the UI curve graph.
    static func dayCurve(config: SkylightConfig, steps: Int = 48) -> [SkylightSample] {
        let count = max(2, steps)
        return (0...count).map { i in
            let h = Double(i) * (24.0 / Double(count))
            return sample(at: h == 24.0 ? 23.999 : h, config: config)
        }
    }

    static func formatHour(_ hour: Double) -> String {
        let normalized = ((hour.truncatingRemainder(dividingBy: 24.0)) + 24.0).truncatingRemainder(dividingBy: 24.0)
        let totalMinutes = Int((normalized * 60.0).rounded()) % (24 * 60)
        let h24 = totalMinutes / 60
        let m = totalMinutes % 60
        let suffix = h24 >= 12 ? "PM" : "AM"
        let h12 = h24 % 12 == 0 ? 12 : h24 % 12
        return String(format: "%d:%02d %@", h12, m, suffix)
    }

    static func statusSummary(isEnabled: Bool, sample: SkylightSample) -> String {
        guard isEnabled else { return "Off" }
        return "\(sample.phase.rawValue) · \(Int(sample.brightnessPercent))% · \(Int(sample.kelvin)) K"
    }
}
