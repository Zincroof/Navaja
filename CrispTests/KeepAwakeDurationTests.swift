import XCTest

final class KeepAwakeDurationTests: XCTestCase {
    func testSecondsAndOrder() {
        XCTAssertNil(KeepAwakeDuration.untilTurnedOff.seconds)
        XCTAssertEqual(KeepAwakeDuration.allCases.compactMap(\.seconds),
                       [900, 1800, 3600, 7200, 14400, 28800])
    }

    func testLabelsHaveNoZeroUnits() {
        XCTAssertFalse(KeepAwakeDuration.hour1.label.contains("0"))
        XCTAssertTrue(KeepAwakeDuration.minutes15.label.contains("15"))
    }

    func testWhenItStops() {
        func stops(plugged: Bool = false, _ percent: Int, power: Bool = false, floor: Int = 0, lid: Bool = false, hot: Bool = false) -> Bool {
            KeepAwakeRules.shouldStop(isPluggedIn: plugged, percent: percent, onlyOnPower: power, floor: floor, lidClosed: lid, isHot: hot)
        }
        XCTAssertFalse(stops(5))
        XCTAssertTrue(stops(90, power: true))
        XCTAssertFalse(stops(plugged: true, 5, power: true, floor: 50))
        XCTAssertTrue(stops(30, floor: 30))
        XCTAssertFalse(stops(31, floor: 30))
        // A closed lid adds a floor and a heat stop, also while plugged in.
        XCTAssertTrue(stops(20, lid: true))
        XCTAssertFalse(stops(21, lid: true))
        XCTAssertTrue(stops(40, floor: 50, lid: true))
        XCTAssertFalse(stops(plugged: true, 10, lid: true))
        XCTAssertTrue(stops(plugged: true, 100, lid: true, hot: true))
        XCTAssertFalse(stops(100, hot: true))
    }
}
