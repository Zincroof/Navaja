import XCTest

final class AlertsTests: XCTestCase {
    func testVolumeAfterSwitch() {
        XCTAssertEqual(AlertsCore.volumeAfterSwitch(current: 80, limit: 50, fades: false), 50)
        XCTAssertNil(AlertsCore.volumeAfterSwitch(current: 30, limit: 50, fades: false))
        XCTAssertEqual(AlertsCore.volumeAfterSwitch(current: 30, limit: 50, fades: true), 30)
        XCTAssertEqual(AlertsCore.volumeAfterSwitch(current: 80, limit: nil, fades: true), 80)
        XCTAssertNil(AlertsCore.volumeAfterSwitch(current: 0, limit: 50, fades: true))
    }

    func testFadeOnlyRisesAndEndsAtTheTarget() {
        let steps = AlertsCore.fadeSteps(to: 40, count: 16)
        XCTAssertEqual(steps.last, 40)
        XCTAssertTrue(zip(steps, steps.dropFirst()).allSatisfy { $0 < $1 })
        XCTAssertTrue(steps[0] < 1)
    }

    func testEachLowDeviceIsNamedOnceUntilCharged() {
        var result = AlertsCore.lowBatteries(["Mouse": 12, "Keyboard": 60], alreadyTold: [])
        XCTAssertEqual(result.tell, ["Mouse"])
        result = AlertsCore.lowBatteries(["Mouse": 11], alreadyTold: result.told)
        XCTAssertTrue(result.tell.isEmpty)
        // Out of range for a while, then a level that wobbles just above the limit.
        result = AlertsCore.lowBatteries([:], alreadyTold: result.told)
        result = AlertsCore.lowBatteries(["Mouse": 17], alreadyTold: result.told)
        XCTAssertTrue(AlertsCore.lowBatteries(["Mouse": 15], alreadyTold: result.told).tell.isEmpty)
        result = AlertsCore.lowBatteries(["Mouse": 90], alreadyTold: result.told)
        XCTAssertEqual(AlertsCore.lowBatteries(["Mouse": 10], alreadyTold: result.told).tell, ["Mouse"])
    }

    func testChargerNotes() {
        XCTAssertEqual(AlertsCore.chargerNote(watts: 20, usual: 96, cable: nil), .slowCharger(watts: 20, usual: 96))
        XCTAssertNil(AlertsCore.chargerNote(watts: 67, usual: 96, cable: nil))
        XCTAssertNil(AlertsCore.chargerNote(watts: 20, usual: 0, cable: nil))
        XCTAssertNil(AlertsCore.chargerNote(watts: nil, usual: 96, cable: nil))
        XCTAssertEqual(AlertsCore.chargerNote(watts: 60, usual: 60, cable: (charger: 140, cable: 60)), .limitingCable(charger: 140, cable: 60))
    }

    func testSystemWatchTellsOnlyWhatLastsAndOnlyOnce() {
        var watch = AlertsCore.SystemWatch()
        func minute(_ m: Double) -> Date { Date(timeIntervalSince1970: 1_000_000 + m * 60) }
        // A short peak, then one that lasts.
        XCTAssertNil(watch.next([.processor], at: minute(0), canTell: true))
        XCTAssertNil(watch.next([], at: minute(1), canTell: true))
        for m in 2...6 { XCTAssertNil(watch.next([.processor], at: minute(Double(m)), canTell: true)) }
        XCTAssertEqual(watch.next([.processor], at: minute(7), canTell: true), .processor)
        XCTAssertNil(watch.next([.processor], at: minute(8), canTell: true))
        // Fine for a while is not enough to say it again, half an hour is.
        for m in 9...20 { XCTAssertNil(watch.next([], at: minute(Double(m)), canTell: true)) }
        for m in 21...30 { XCTAssertNil(watch.next([.processor], at: minute(Double(m)), canTell: true)) }
        for m in 31...61 { XCTAssertNil(watch.next([], at: minute(Double(m)), canTell: true)) }
        for m in 62...66 { XCTAssertNil(watch.next([.processor], at: minute(Double(m)), canTell: true)) }
        XCTAssertEqual(watch.next([.processor], at: minute(67), canTell: true), .processor)
    }

    func testSystemWatchWaitsForAGoodMomentAndSaysOneThingAtATime() {
        var watch = AlertsCore.SystemWatch()
        func minute(_ m: Double) -> Date { Date(timeIntervalSince1970: 1_000_000 + m * 60) }
        XCTAssertNil(watch.next([.disk, .heat], at: minute(0), canTell: false))
        XCTAssertNil(watch.next([.disk, .heat], at: minute(1), canTell: false))
        XCTAssertEqual(watch.next([.disk, .heat], at: minute(2), canTell: true), .disk)
        XCTAssertEqual(watch.next([.disk, .heat], at: minute(3), canTell: true), .heat)
        XCTAssertNil(watch.next([.disk, .heat], at: minute(4), canTell: true))
    }

    func testSystemWatchStartsOverAfterSleep() {
        var watch = AlertsCore.SystemWatch()
        func minute(_ m: Double) -> Date { Date(timeIntervalSince1970: 1_000_000 + m * 60) }
        XCTAssertNil(watch.next([.memory], at: minute(0), canTell: true))
        XCTAssertNil(watch.next([.memory], at: minute(400), canTell: true))
        for m in 401...404 { XCTAssertNil(watch.next([.memory], at: minute(Double(m)), canTell: true)) }
        XCTAssertEqual(watch.next([.memory], at: minute(405), canTell: true), .memory)
    }
}
