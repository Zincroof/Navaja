import XCTest

final class DisplayAutomationTests: XCTestCase {
    private func layout(_ x: Int, width: Int = 1920) -> DisplayLayout {
        DisplayLayout(spots: ["A": .init(x: 0, y: 0, width: 1512, height: 982, isHiDPI: true, refreshRate: 120),
                              "B": .init(x: x, y: 0, width: width, height: 1080, isHiDPI: false, refreshRate: 60)])
    }

    func testLayoutSteps() {
        func step(_ now: DisplayLayout, _ saved: DisplayLayout?, set: Bool = false, woke: Bool = false) -> DisplayLayout.Step {
            DisplayLayout.step(current: now, saved: saved, setChanged: set, justWoke: woke)
        }
        XCTAssertEqual(step(layout(1512), nil, set: true), .save)
        XCTAssertEqual(step(layout(1512), layout(1512), set: true, woke: true), .keep)
        XCTAssertEqual(step(layout(-1920), layout(1512)), .save)
        XCTAssertEqual(step(layout(-1920), layout(1512), set: true), .restore)
        XCTAssertEqual(step(layout(1512, width: 1280), layout(1512), woke: true), .restore)
        XCTAssertEqual(layout(1).key, layout(2).key)
    }

    func testRulesActOnlyOnAChange() {
        let app = PresetRule(presetID: UUID(), trigger: .app(bundleID: "tv", name: "TV"))
        let battery = PresetRule(presetID: UUID(), trigger: .battery)
        let desk = PresetRule(presetID: UUID(), trigger: .displays(uuids: ["A", "B"], names: ""))
        let rules = [app, battery, desk]
        let first = PresetRule.changes(rules, before: [:], state: .init(displays: ["A"], apps: ["tv"], isOnBattery: true))
        XCTAssertTrue(first.begin.isEmpty && first.end.isEmpty)
        let second = PresetRule.changes(rules, before: first.now, state: .init(displays: ["A", "B"], apps: [], isOnBattery: false))
        XCTAssertEqual(second.begin, [desk])
        XCTAssertEqual(second.end, [app])
        let third = PresetRule.changes(rules, before: second.now, state: .init(displays: ["A", "B", "C"], apps: ["tv"], isOnBattery: true))
        XCTAssertEqual(third.begin, [app, battery])
        XCTAssertTrue(third.end.isEmpty)
    }

    func testOverlappingAppRulesPutTheRightStateBack() {
        func state(_ brightness: Double?, hdr: Bool?) -> DisplayPreset {
            DisplayPreset(name: "", icon: "", displays: [DisplayPresetEntry(displayUUID: "A", brightness: brightness, hdr: hdr)])
        }
        let first = UUID(), second = UUID()
        // The first rule turned HDR on and dimmed; the second then changed the brightness only.
        var replaced: [PresetRule.Replaced] = [.init(rule: first, state: state(0.8, hdr: false)), .init(rule: second, state: state(0.3, hdr: nil))]
        let now = PresetRule.end(first, in: &replaced)
        XCTAssertEqual(now?.displays.first?.hdr, false)
        XCTAssertNil(now?.displays.first?.brightness)
        XCTAssertEqual(PresetRule.end(second, in: &replaced)?.displays.first?.brightness, 0.8)
        XCTAssertTrue(replaced.isEmpty)
        // Ended in the opposite order, each puts back its own.
        replaced = [.init(rule: first, state: state(0.8, hdr: false)), .init(rule: second, state: state(0.3, hdr: nil))]
        XCTAssertEqual(PresetRule.end(second, in: &replaced)?.displays.first?.brightness, 0.3)
        XCTAssertEqual(PresetRule.end(first, in: &replaced)?.displays.first?.brightness, 0.8)
    }

    func testNextFavorite() {
        let list = ["c", "b", "a"]
        XCTAssertEqual(FavoriteOrder.next(after: "c", favorites: ["a", "c"], in: list), "a")
        XCTAssertEqual(FavoriteOrder.next(after: "a", favorites: ["a", "c"], in: list), "c")
        XCTAssertEqual(FavoriteOrder.next(after: "b", favorites: ["a", "c"], in: list), "c")
        XCTAssertNil(FavoriteOrder.next(after: "a", favorites: ["a"], in: list))
        XCTAssertNil(FavoriteOrder.next(after: "a", favorites: ["z"], in: list))
    }
}
