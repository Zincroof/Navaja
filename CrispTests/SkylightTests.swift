import XCTest

final class SkylightTests: XCTestCase {
    func testNightHoursStayAtFloorValues() {
        let config = SkylightConfig(
            isEnabled: true,
            wakeHour: 7.0,
            windDownHour: 22.0,
            peakBrightness: 85.0,
            nightBrightness: 35.0,
            peakKelvin: 6500.0,
            nightKelvin: 3000.0
        )
        let lateNight = SkylightCore.sample(at: 2.0, config: config)
        XCTAssertEqual(lateNight.phase, .night)
        XCTAssertEqual(lateNight.elevation, 0.0)
        XCTAssertEqual(lateNight.brightnessPercent, 35.0)
        XCTAssertEqual(lateNight.kelvin, 3000.0)

        let afterWindDown = SkylightCore.sample(at: 22.5, config: config)
        XCTAssertEqual(afterWindDown.phase, .night)
        XCTAssertEqual(afterWindDown.brightnessPercent, 35.0)
    }

    func testSolarNoonHitsPeakValues() {
        let config = SkylightConfig(
            isEnabled: true,
            wakeHour: 7.0,
            windDownHour: 21.0,
            peakBrightness: 90.0,
            nightBrightness: 30.0,
            peakKelvin: 6500.0,
            nightKelvin: 2900.0
        )
        // Midpoint of 7..21 is 14.0.
        let noon = SkylightCore.sample(at: 14.0, config: config)
        XCTAssertEqual(noon.phase, .midday)
        XCTAssertEqual(noon.elevation, 1.0, accuracy: 0.001)
        XCTAssertEqual(noon.brightnessPercent, 90.0)
        XCTAssertEqual(noon.kelvin, 6500.0)
    }

    func testPhasesProgressSmoothlyAcrossDay() {
        let config = SkylightConfig(isEnabled: true, wakeHour: 7.0, windDownHour: 22.0)
        let dawn = SkylightCore.sample(at: 8.5, config: config)
        let midday = SkylightCore.sample(at: 13.0, config: config)
        let golden = SkylightCore.sample(at: 18.0, config: config)
        let twilight = SkylightCore.sample(at: 21.0, config: config)

        XCTAssertEqual(dawn.phase, .dawn)
        XCTAssertEqual(midday.phase, .midday)
        XCTAssertEqual(golden.phase, .golden)
        XCTAssertEqual(twilight.phase, .twilight)
        XCTAssertGreaterThan(midday.brightnessPercent, dawn.brightnessPercent)
        XCTAssertGreaterThan(golden.brightnessPercent, twilight.brightnessPercent)
        XCTAssertGreaterThan(midday.kelvin, twilight.kelvin)
    }

    func testBatteryModeCapAppliesOnlyToBuiltinDisplay() {
        XCTAssertEqual(
            SkylightCore.effectiveBrightness(targetPercent: 85, isBuiltin: true, batteryCapPercent: 45),
            45
        )
        XCTAssertEqual(
            SkylightCore.effectiveBrightness(targetPercent: 30, isBuiltin: true, batteryCapPercent: 45),
            30
        )
        XCTAssertEqual(
            SkylightCore.effectiveBrightness(targetPercent: 85, isBuiltin: false, batteryCapPercent: 45),
            85
        )
    }

    func testFormattingAndCurveGeneration() {
        XCTAssertEqual(SkylightCore.formatHour(0.0), "12:00 AM")
        XCTAssertEqual(SkylightCore.formatHour(7.5), "7:30 AM")
        XCTAssertEqual(SkylightCore.formatHour(12.0), "12:00 PM")
        XCTAssertEqual(SkylightCore.formatHour(22.25), "10:15 PM")
        let curve = SkylightCore.dayCurve(config: SkylightConfig(), steps: 24)
        XCTAssertEqual(curve.count, 25)
    }
}
