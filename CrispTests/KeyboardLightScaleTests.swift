import XCTest

final class KeyboardLightScaleTests: XCTestCase {
    func testStopsPerSetting() {
        XCTAssertEqual(KeyboardLightScale.stops(extraDim: false, deepest: true).count, 17)
        XCTAssertEqual(KeyboardLightScale.stops(extraDim: true, deepest: false).count, 25)
        XCTAssertEqual(KeyboardLightScale.stops(extraDim: true, deepest: true).count, 28)
    }

    func testSteadyStopsRiseAndOnlyExtraOnesAreBelowMinimum() {
        let stops = KeyboardLightScale.stops(extraDim: true, deepest: false)
        for (low, high) in zip(stops, stops.dropFirst()) { XCTAssertLessThan(low.request, high.request) }
        XCTAssertEqual(stops.filter(\.isBelowMinimum).count, 8)
        XCTAssertTrue(stops.filter(\.isBelowMinimum).allSatisfy { $0.request < KeyboardLightScale.lowestRegular })
    }

    func testNativeMarkOnlyWithLevelsBelowIt() {
        XCTAssertEqual(KeyboardLightScale.nativeMarks(in: KeyboardLightScale.stops(extraDim: false, deepest: true)), [])
        XCTAssertEqual(KeyboardLightScale.nativeMarks(in: KeyboardLightScale.stops(extraDim: true, deepest: false)), [9.0 / 24])
        XCTAssertEqual(KeyboardLightScale.nativeMarks(in: KeyboardLightScale.stops(extraDim: true, deepest: true)), [12.0 / 27])
        XCTAssertEqual(KeyboardLightScale.nativeMarks(in: [.off]), [])
    }

    func testNearestNeverPicksAFade() {
        let stops = KeyboardLightScale.stops(extraDim: true, deepest: true)
        XCTAssertEqual(stops[KeyboardLightScale.nearestIndex(to: 0, in: stops)], .off)
        XCTAssertEqual(stops[KeyboardLightScale.nearestIndex(to: 0.0001, in: stops)], .night(0.0001))
        XCTAssertEqual(stops[KeyboardLightScale.nearestIndex(to: 0.0625, in: stops)], .regular(0.0625))
        XCTAssertEqual(stops[KeyboardLightScale.nearestIndex(to: .nan, in: stops)], .off)
    }

    func testFadeStaysInItsBand() {
        for center in [0.10, 0.25, 0.50] {
            var plan = KeyboardFadePlan(center: center)
            var now = 100.0
            var command: KeyboardFadePlan.Command? = plan.begin(at: now)
            for _ in 0..<500 {
                guard let current = command else { return XCTFail("left the band at \(center)") }
                XCTAssertTrue((100...60_000).contains(current.milliseconds))
                XCTAssertGreaterThanOrEqual(current.next, 0.1)
                now += current.next + 0.005  // a timer is always a little late
                XCTAssertEqual(plan.value(at: now), center, accuracy: max(0.0024, center * 0.1))
                command = plan.turn(at: now)
            }
        }
    }

    func testALateTimerAsksForARestart() {
        var plan = KeyboardFadePlan(center: 0.10)
        _ = plan.begin(at: 0)
        XCTAssertNil(plan.turn(at: 60))
    }
}
