import XCTest

final class MenuBarRulesTests: XCTestCase {
    func testShowsAll() {
        XCTAssertFalse(MenuBarRules().showsAll(hasExternalDisplay: true, front: "com.a"))
        XCTAssertTrue(MenuBarRules(withExternalDisplay: true).showsAll(hasExternalDisplay: true, front: nil))
        XCTAssertFalse(MenuBarRules(withExternalDisplay: true).showsAll(hasExternalDisplay: false, front: "com.a"))
        XCTAssertTrue(MenuBarRules(apps: ["com.a"]).showsAll(hasExternalDisplay: false, front: "com.a"))
        XCTAssertFalse(MenuBarRules(apps: ["com.a"]).showsAll(hasExternalDisplay: false, front: "com.b"))
    }

    func testBattery() {
        let rules = MenuBarRules(batteryWhenLow: true)
        XCTAssertTrue(rules.showsBattery(percent: 20, isPluggedIn: false))
        XCTAssertFalse(rules.showsBattery(percent: 21, isPluggedIn: false))
        XCTAssertFalse(rules.showsBattery(percent: 5, isPluggedIn: true))
        XCTAssertFalse(rules.showsBattery(percent: nil, isPluggedIn: false))
        XCTAssertFalse(MenuBarRules().showsBattery(percent: 5, isPluggedIn: false))
    }

    func testSaving() throws {
        let rules = MenuBarRules(withExternalDisplay: true, batteryWhenLow: true, apps: ["com.a"])
        XCTAssertEqual(try JSONDecoder().decode(MenuBarRules.self, from: JSONEncoder().encode(rules)), rules)
        XCTAssertEqual(try JSONDecoder().decode(MenuBarRules.self, from: Data("{}".utf8)), MenuBarRules())
    }

    func testSpacing() {
        XCTAssertEqual(MenuBarSpacing(points: nil), .standard)
        XCTAssertEqual(MenuBarSpacing(points: 0), .smallest)
        XCTAssertEqual(MenuBarSpacing(points: 7), .smaller)
        XCTAssertEqual(MenuBarSpacing(points: 40), .standard)
        for one in MenuBarSpacing.allCases { XCTAssertEqual(MenuBarSpacing(points: one.rawValue), one) }
    }
}
