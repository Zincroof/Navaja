import XCTest

final class LogitechLightingTests: XCTestCase {
    private func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    /// A newer keyboard: keys with every effect in its own order, and a logo with only a colour.
    private let newer = LogitechLighting.Layout(device: 2, feature: 0x0f, isNewer: true, zones: [
        .init(index: 0, effects: [.steady: 1]),
        .init(index: 1, effects: [.steady: 1, .cycle: 2, .wave: 3, .breathing: 4])
    ])

    private func commands(_ effect: LogitechLighting.Effect, level: Double = 1, on layout: LogitechLighting.Layout) -> [String] {
        LogitechLighting.commands(effect, color: .white, level: level, speed: 1, direction: .left, on: layout).map(hex)
    }

    func testHandingBack() {
        XCTAssertEqual(LogitechLighting.handBack(LogitechLighting.g213).map(hex), ["11ff0c3a0003ffffff0000271064000000000000"])
        XCTAssertEqual(LogitechLighting.handBack(newer).map(hex), ["11020f5a01000000000000000000000000000000"])
    }

    func testNewerKeyboard() {
        // Software takes over first; the logo has no wave, so it takes the colour.
        XCTAssertEqual(commands(.wave, on: newer), [
            "11020f5a01030500000000000000000000000000",
            "11020f1a0001ffffff0200000000000001000000",
            "11020f1a0103000000000003e806640301000000"
        ])
        XCTAssertEqual(commands(.wave, level: 0, on: newer).last, "11020f1a01010000000200000000000001000000")
        XCTAssertEqual(newer.effects, LogitechLighting.Effect.allCases)
        XCTAssertEqual(LogitechLighting.Layout(feature: 1, zones: [newer.zones[0]]).effects, [.steady])
    }

    func testEffectCommands() {
        func command(_ effect: LogitechLighting.Effect, level: Double = 1) -> String {
            commands(effect, level: level, on: LogitechLighting.g213).joined()
        }
        XCTAssertEqual(command(.steady), "11ff0c3a0001ffb4aa0200000000000000000000")
        XCTAssertEqual(command(.breathing), "11ff0c3a0002ffb4aa03e8006400000000000000")
        XCTAssertEqual(command(.cycle), "11ff0c3a0003ffffff000003e864000000000000")
        XCTAssertEqual(command(.wave), "11ff0c3a0004000000000003e806640300000000")
        for effect in LogitechLighting.Effect.allCases {
            XCTAssertEqual(command(effect, level: 0), "11ff0c3a00010000000200000000000000000000")
        }
        XCTAssertEqual(command(.wave, level: 0.01), "11ff0c3a0004000000000003e806010300000000")
    }

    func testSpeedStaysBetweenOneAndTwentySeconds() {
        XCTAssertEqual(LogitechLighting.milliseconds(speed: -1), 20_000)
        XCTAssertEqual(LogitechLighting.milliseconds(speed: 0), 20_000)
        XCTAssertEqual(LogitechLighting.milliseconds(speed: 1), 1_000)
        XCTAssertEqual(LogitechLighting.milliseconds(speed: 9), 1_000)
    }

    func testDimming() {
        let color = LogitechLighting.Color(red: 255, green: 100, blue: 0)
        XCTAssertEqual(color.dimmed(to: 1), color)
        XCTAssertEqual(color.dimmed(to: 0), LogitechLighting.Color(red: 0, green: 0, blue: 0))
        XCTAssertEqual(color.dimmed(to: 0.01), LogitechLighting.Color(red: 1, green: 1, blue: 0))
        XCTAssertLessThan(color.dimmed(to: 0.5).red, 64)
    }
}
