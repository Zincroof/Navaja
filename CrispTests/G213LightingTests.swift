import XCTest

final class G213LightingTests: XCTestCase {
    private func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    func testCommandsMatchTheKnownFormat() {
        XCTAssertEqual(hex(G213Lighting.steady(.white)), "11ff0c3a0001ffb4aa0200000000000000000000")
        XCTAssertEqual(hex(G213Lighting.cycle(milliseconds: 0x2710)), "11ff0c3a0003ffffff0000271064000000000000")
    }

    func testEffectCommands() {
        func command(_ effect: G213Lighting.Effect, level: Double = 1) -> String {
            hex(G213Lighting.command(effect, color: .white, level: level, speed: 1, direction: .left))
        }
        XCTAssertEqual(command(.steady), "11ff0c3a0001ffb4aa0200000000000000000000")
        XCTAssertEqual(command(.breathing), "11ff0c3a0002ffb4aa03e8006400000000000000")
        XCTAssertEqual(command(.cycle), "11ff0c3a0003ffffff000003e864000000000000")
        XCTAssertEqual(command(.wave), "11ff0c3a0004000000000003e806640300000000")
        for effect in G213Lighting.Effect.allCases {
            XCTAssertEqual(command(effect, level: 0), "11ff0c3a00010000000200000000000000000000")
        }
        XCTAssertEqual(command(.wave, level: 0.01), "11ff0c3a0004000000000003e806010300000000")
    }

    func testSpeedStaysBetweenOneAndTwentySeconds() {
        XCTAssertEqual(G213Lighting.milliseconds(speed: -1), 20_000)
        XCTAssertEqual(G213Lighting.milliseconds(speed: 0), 20_000)
        XCTAssertEqual(G213Lighting.milliseconds(speed: 1), 1_000)
        XCTAssertEqual(G213Lighting.milliseconds(speed: 9), 1_000)
    }

    func testDimming() {
        let color = G213Lighting.Color(red: 255, green: 100, blue: 0)
        XCTAssertEqual(color.dimmed(to: 1), color)
        XCTAssertEqual(color.dimmed(to: 0), G213Lighting.Color(red: 0, green: 0, blue: 0))
        XCTAssertEqual(color.dimmed(to: 0.01), G213Lighting.Color(red: 1, green: 1, blue: 0))
        XCTAssertLessThan(color.dimmed(to: 0.5).red, 64)
    }
}
