import XCTest

final class ExtraDimMathTests: XCTestCase {
    private func walk(up: Bool, from level: Double, brightness: Double, builtin: Bool) -> [Double] {
        var levels: [Double] = [], level = level
        while let next = ExtraDimMath.next(level: level, up: up, brightness: brightness, isBuiltin: builtin),
              next != level, levels.count < 50 {
            level = next
            levels.append(next)
        }
        return levels
    }

    func testNothingHappensAboveTheMinimum() {
        XCTAssertNil(ExtraDimMath.next(level: 0, up: false, brightness: 50, isBuiltin: true))
        XCTAssertNil(ExtraDimMath.next(level: 0, up: false, brightness: 12.5, isBuiltin: true))
        XCTAssertNil(ExtraDimMath.next(level: 0, up: false, brightness: 6.25, isBuiltin: false))
    }

    func testBuiltinDimsFromItsLowestStepThenHandsOffToBacklightOff() {
        XCTAssertEqual(walk(up: false, from: 0, brightness: 6.25, builtin: true).count, 8)
        XCTAssertNil(ExtraDimMath.next(level: 1, up: false, brightness: 6.25, isBuiltin: true))
        // Backlight off is macOS's own step in both directions.
        XCTAssertNil(ExtraDimMath.next(level: 1, up: true, brightness: 0, isBuiltin: true))
    }

    func testExternalStaysAtTheDarkestLevel() {
        XCTAssertEqual(walk(up: false, from: 0, brightness: 0, builtin: false).last, 1)
        XCTAssertEqual(ExtraDimMath.next(level: 1, up: false, brightness: 0, isBuiltin: false), 1)
    }

    func testUpRetracesTheWayBackThenReleases() {
        let up = walk(up: true, from: 1, brightness: 6.25, builtin: true)
        XCTAssertEqual(up.count, 8)
        XCTAssertEqual(up.last, 0)
        XCTAssertNil(ExtraDimMath.next(level: 0, up: true, brightness: 6.25, isBuiltin: true))
    }

    func testALevelBetweenStopsStillMoves() {
        XCTAssertEqual(ExtraDimMath.next(level: 0.3, up: false, brightness: 0, isBuiltin: false), 0.375)
        XCTAssertEqual(ExtraDimMath.next(level: 0.3, up: true, brightness: 0, isBuiltin: false), 0.25)
    }

    func testNeverOpaque() {
        XCTAssertEqual(ExtraDimMath.alpha(level: 5), ExtraDimMath.maxAlpha)
        XCTAssertLessThan(ExtraDimMath.maxAlpha, 0.9)
    }
}
