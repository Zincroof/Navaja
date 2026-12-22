import XCTest

final class DisplayAdviceTests: XCTestCase {
    private typealias Mode = DisplayAdviceCore.Mode
    private func mode(_ id: Int32, _ w: Int, _ h: Int, _ px: Int, _ hz: Double) -> Mode { Mode(id: id, width: w, height: h, pixelWidth: px, refresh: hz) }

    func testFasterAtTheSameSize() {
        let now = mode(1, 1920, 1080, 1920, 60), fast = mode(2, 1920, 1080, 1920, 144)
        XCTAssertEqual(DisplayAdviceCore.notes(current: now, modes: [now, fast], nativeWidth: 1920, isBuiltin: false), [.faster(fast)])
        XCTAssertEqual(DisplayAdviceCore.notes(current: fast, modes: [now, fast], nativeWidth: 1920, isBuiltin: false), [])
    }

    func testNearlyEqualRatesAreTheSame() {
        let now = mode(1, 1920, 1080, 1920, 59.94)
        XCTAssertEqual(DisplayAdviceCore.notes(current: now, modes: [now, mode(2, 1920, 1080, 1920, 60)], nativeWidth: 1920, isBuiltin: false), [])
    }

    func testFasterOnlyAtAnotherSize() {
        let now = mode(1, 3840, 2160, 3840, 60), other = mode(2, 2560, 1440, 2560, 144), tiny = mode(3, 640, 480, 640, 200)
        XCTAssertEqual(DisplayAdviceCore.notes(current: now, modes: [now, other, tiny], nativeWidth: 3840, isBuiltin: false), [.fasterAtOtherSize(other)])
    }

    func testSharperNeverCostsSpeed() {
        let now = mode(1, 1920, 1080, 1920, 144), sharpSlow = mode(2, 1920, 1080, 3840, 60), sharp = mode(3, 1920, 1080, 3840, 144)
        XCTAssertEqual(DisplayAdviceCore.notes(current: now, modes: [now, sharpSlow], nativeWidth: 3840, isBuiltin: false), [])
        XCTAssertEqual(DisplayAdviceCore.notes(current: now, modes: [now, sharpSlow, sharp], nativeWidth: 3840, isBuiltin: false), [.sharper(sharp)])
    }

    func testScalingIsNamedOnlyForUnevenExternals() {
        let now = mode(1, 2560, 1440, 5120, 60)
        XCTAssertEqual(DisplayAdviceCore.notes(current: now, modes: [now], nativeWidth: 3840, isBuiltin: false), [.scaled(from: 5120, to: 3840)])
        XCTAssertEqual(DisplayAdviceCore.notes(current: now, modes: [now], nativeWidth: 3840, isBuiltin: true), [])
        XCTAssertEqual(DisplayAdviceCore.notes(current: now, modes: [now], nativeWidth: 5120, isBuiltin: false), [])
    }

    func testBluetoothHintNeedsBoth() {
        XCTAssertTrue(DisplayAdviceCore.mayDisturbBluetooth(usbSpeeds: [480_000_000, 5_000_000_000], playsOverBluetooth: true))
        XCTAssertFalse(DisplayAdviceCore.mayDisturbBluetooth(usbSpeeds: [480_000_000], playsOverBluetooth: true))
        XCTAssertFalse(DisplayAdviceCore.mayDisturbBluetooth(usbSpeeds: [10_000_000_000], playsOverBluetooth: false))
    }

    func testLastingExtrasFollowTheirRule() {
        var desk = PresetRule(presetID: nil, trigger: .displays(uuids: ["A"], names: ""))
        XCTAssertFalse(PresetRule.wants(\.keepsAwake, [desk], state: .init(displays: ["A"])))
        desk.extras = .init(keepsAwake: true)
        XCTAssertTrue(PresetRule.wants(\.keepsAwake, [desk], state: .init(displays: ["A"])))
        XCTAssertFalse(PresetRule.wants(\.keepsAwake, [desk], state: .init(displays: ["A", "B"])))
        XCTAssertFalse(PresetRule.wants(\.usesBatteryMode, [desk], state: .init(displays: ["A"])))
    }

    func testRulesFromOlderVersionsStillLoad() throws {
        struct Old: Codable { var id: UUID; var presetID: UUID; var trigger: PresetRule.Trigger }
        let old = Old(id: UUID(), presetID: UUID(), trigger: .battery)
        let new = try JSONDecoder().decode(PresetRule.self, from: JSONEncoder().encode(old))
        XCTAssertEqual(new, PresetRule(id: old.id, presetID: old.presetID, trigger: .battery))
    }
}
