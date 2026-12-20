import Foundation

/// Lighting commands for Logitech keyboards.
/// Format from G213Colors, PeriHub and libratbag (all MIT, see ACKNOWLEDGMENTS.md).
/// The keyboard plays the effects itself, so a moving one costs the Mac nothing. It keeps none of
/// it: unplugged, it starts again with its own lighting.
enum LogitechLighting {
    /// Where a keyboard takes lighting commands, as it describes itself.
    struct Layout: Equatable {
        struct Zone: Equatable {
            var index: UInt8
            /// The place of each effect in the zone's own list.
            var effects: [Effect: UInt8]
        }

        /// Its number behind a receiver, 0xFF on a cable.
        var device: UInt8 = 0xFF
        var feature: UInt8
        /// Newer keyboards have to be told first that software takes over.
        var isNewer = false
        var zones: [Zone]

        var effects: [Effect] { Effect.allCases.filter { effect in zones.contains { $0.effects[effect] != nil } } }
    }

    /// The G213 is known without asking, so nothing it sends has to be listened to.
    static let g213ProductID = 0xc336
    static let g213 = Layout(feature: 0x0c, zones: [.init(index: 0, effects: [.steady: 1, .breathing: 2, .cycle: 3, .wave: 4])])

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

        /// Logitech's number for it, the same on every keyboard.
        var id: Int {
            switch self {
            case .steady: 0x01
            case .breathing: 0x0A
            case .cycle: 0x03
            case .wave: 0x04
            }
        }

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

    /// The commands for an effect on all zones. Level 0 is off whatever the effect.
    static func commands(_ effect: Effect, color: Color, level: Double, speed: Double,
                         direction: WaveDirection, on layout: Layout) -> [[UInt8]] {
        // The G213's white is tuned to its own LEDs.
        let color = color == .white && layout != g213 ? Color(red: 255, green: 255, blue: 255) : color
        let time = LogitechHIDPP.bytes(Int(milliseconds(speed: speed)))
        let percent = UInt8(max(1, (100 * pow(min(1, level), 2.2)).rounded()))
        let dimmed = color.dimmed(to: level)
        let steady = [dimmed.red, dimmed.green, dimmed.blue, 0x02]
        let body: [UInt8] = switch effect {
        case .steady: steady
        case .breathing: [dimmed.red, dimmed.green, dimmed.blue] + time + [0x00, 0x64]
        case .cycle: [0xff, 0xff, 0xff, 0x00, 0x00] + time + [percent]
        case .wave: [0, 0, 0, 0, 0] + time + [direction.rawValue, percent, time[0]]
        }
        let commands = layout.zones.compactMap { zone -> [UInt8]? in
            if level > 0, let place = zone.effects[effect] { return command(zone, place, body, layout) }
            // A zone without the effect, such as a logo, takes the colour.
            return zone.effects[.steady].map { command(zone, $0, steady, layout) }
        }
        return (layout.isNewer ? [control(true, layout)] : []) + commands
    }

    /// Back to the keyboard's own lighting. An older one has no command for that, so the
    /// colour cycle they start up with.
    static func handBack(_ layout: Layout) -> [[UInt8]] {
        if layout.isNewer { return [control(false, layout)] }
        return layout.zones.compactMap { zone in
            zone.effects[.cycle].map { command(zone, $0, [0xff, 0xff, 0xff, 0x00, 0x00, 0x27, 0x10, 0x64], layout) }
        }
    }

    private static func control(_ software: Bool, _ layout: Layout) -> [UInt8] {
        LogitechHIDPP.request(device: layout.device, index: layout.feature, function: 5, software ? [1, 3, 5] : [1, 0, 0])
    }

    private static func command(_ zone: Layout.Zone, _ place: UInt8, _ body: [UInt8], _ layout: Layout) -> [UInt8] {
        let padded = body + [UInt8](repeating: 0, count: 10 - body.count)
        // The last byte keeps it out of the keyboard's permanent memory; the two kinds count differently.
        return LogitechHIDPP.request(device: layout.device, index: layout.feature, function: layout.isNewer ? 1 : 3,
                                     [zone.index, place] + padded + [layout.isNewer ? 1 : 0])
    }
}
