import Foundation

/// Lighting commands for the Logitech G213 (USB 046d:c336).
/// Format from G213Colors and, for the wave, PeriHub (both MIT, see ACKNOWLEDGMENTS.md).
/// The keyboard plays the effects itself, so a moving one costs the Mac nothing. It keeps none of it: unplugged, it starts again with its own colour cycle.
enum G213Lighting {
    static let vendorID = 0x046d
    static let productID = 0xc336
    /// The vendor collection the commands belong to, on the second of its two interfaces.
    static let usagePage = 0xff43
    static let reportID = 0x11

    struct Color: Codable, Equatable {
        var red: UInt8, green: UInt8, blue: UInt8

        /// Looks white on a G213, whose LEDs run blue and green at equal values.
        static let white = Color(red: 0xff, green: 0xb4, blue: 0xaa)

        /// `level` 0...1 as the eye sees it. A lit channel never rounds down to nothing,
        /// so the lowest level is the dimmest the keyboard can show, not off.
        func dimmed(to level: Double) -> Color {
            guard level > 0 else { return Color(red: 0, green: 0, blue: 0) }
            let light = pow(min(1, level), 2.2)
            func scale(_ value: UInt8) -> UInt8 {
                value == 0 ? 0 : UInt8(max(1, (Double(value) * light).rounded()))
            }
            return Color(red: scale(red), green: scale(green), blue: scale(blue))
        }
    }

    enum Effect: String, CaseIterable {
        case steady, breathing, cycle, wave

        /// The cycle and the wave run through every colour.
        var usesColor: Bool { self == .steady || self == .breathing }
    }

    enum WaveDirection: UInt8, CaseIterable {
        case right = 1, left = 6, vertical = 2, outwards = 3, inwards = 8
    }

    /// `speed` 0...1 as the time of one round, 20 s to 1 s. Never faster: quick flashing
    /// can trigger seizures.
    static func milliseconds(speed: Double) -> UInt16 {
        UInt16((20_000 * pow(0.05, min(1, max(0, speed)))).rounded())
    }

    /// The command for an effect. Level 0 is off whatever the effect.
    static func command(_ effect: Effect, color: Color, level: Double, speed: Double,
                        direction: WaveDirection) -> [UInt8] {
        let time = milliseconds(speed: speed)
        guard level > 0 else { return steady(color.dimmed(to: 0)) }
        let percent = UInt8(max(1, (100 * pow(min(1, level), 2.2)).rounded()))
        switch effect {
        case .steady: return steady(color.dimmed(to: level))
        case .breathing: return breathing(color.dimmed(to: level), milliseconds: time)
        case .cycle: return cycle(milliseconds: time, percent: percent)
        case .wave: return wave(direction, milliseconds: time, percent: percent)
        }
    }

    /// One steady colour on all five zones.
    static func steady(_ color: Color) -> [UInt8] {
        padded([0x11, 0xff, 0x0c, 0x3a, 0x00, 0x01, color.red, color.green, color.blue, 0x02])
    }

    /// The colour cycle the keyboard starts up with.
    static func cycle(milliseconds: UInt16, percent: UInt8 = 100) -> [UInt8] {
        padded([0x11, 0xff, 0x0c, 0x3a, 0x00, 0x03, 0xff, 0xff, 0xff, 0x00, 0x00,
                UInt8(milliseconds >> 8), UInt8(milliseconds & 0xff), percent])
    }

    static func breathing(_ color: Color, milliseconds: UInt16) -> [UInt8] {
        padded([0x11, 0xff, 0x0c, 0x3a, 0x00, 0x02, color.red, color.green, color.blue,
                UInt8(milliseconds >> 8), UInt8(milliseconds & 0xff), 0x00, 0x64])
    }

    static func wave(_ direction: WaveDirection, milliseconds: UInt16, percent: UInt8) -> [UInt8] {
        let high = UInt8(milliseconds >> 8)
        return padded([0x11, 0xff, 0x0c, 0x3a, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00,
                       high, UInt8(milliseconds & 0xff), direction.rawValue, percent, high])
    }

    private static func padded(_ bytes: [UInt8]) -> [UInt8] {
        bytes + [UInt8](repeating: 0, count: 20 - bytes.count)
    }
}
