import XCTest

final class SpaceScenarioTests: XCTestCase {
    func testDisplayTopologyKeyIsOrderIndependent() {
        let d1 = SpaceScenarioCore.DisplaySnapshot(presetUUID: "B-UUID", name: "Studio", width: 2560, height: 1440, isHiDPI: true, refreshRate: 60, originX: 0, originY: 0)
        let d2 = SpaceScenarioCore.DisplaySnapshot(presetUUID: "A-UUID", name: "Built-in", width: 1512, height: 982, isHiDPI: true, refreshRate: 120, originX: -1512, originY: 0)

        XCTAssertEqual(
            SpaceScenarioCore.displayTopologyKey(for: [d1, d2]),
            SpaceScenarioCore.displayTopologyKey(for: [d2, d1])
        )
        XCTAssertEqual(SpaceScenarioCore.displayTopologyKey(uuids: ["B-UUID", "A-UUID"]), "A-UUID|B-UUID")
    }

    func testMatchingAutoScenarioRequiresGlobalAndScenarioFlags() {
        let d1 = SpaceScenarioCore.DisplaySnapshot(presetUUID: "DISP-1", name: "LG 4K", width: 2560, height: 1440, isHiDPI: true, refreshRate: 60, originX: 0, originY: 0)
        let manual = SpaceScenarioCore.Scenario(name: "Manual", displays: [d1], autoApplyOnDisplayTopology: false)
        let auto = SpaceScenarioCore.Scenario(name: "Desk", displays: [d1], autoApplyOnDisplayTopology: true)

        var cfg = SpaceScenarioCore.Config(scenarios: [manual, auto], autoApplyByDisplaySet: false)
        XCTAssertNil(SpaceScenarioCore.matchingAutoScenario(for: "DISP-1", in: cfg))

        cfg.autoApplyByDisplaySet = true
        XCTAssertEqual(SpaceScenarioCore.matchingAutoScenario(for: "DISP-1", in: cfg)?.name, "Desk")
        XCTAssertNil(SpaceScenarioCore.matchingAutoScenario(for: "OTHER", in: cfg))
    }

    func testPlanWindowAssignmentsMatchesTitleFirstThenPosition() {
        let s1 = SpaceScenarioCore.WindowSnapshot(bundleID: "com.apple.Safari", appName: "Safari", title: "Docs", x: 0, y: 0, width: 800, height: 600)
        let s2 = SpaceScenarioCore.WindowSnapshot(bundleID: "com.apple.Safari", appName: "Safari", title: "Unmatched", x: 800, y: 0, width: 800, height: 600)

        let candidates = [
            SpaceScenarioCore.WindowCandidate(index: 0, title: "Random Tab"),
            SpaceScenarioCore.WindowCandidate(index: 1, title: "Docs")
        ]

        let plan = SpaceScenarioCore.planWindowAssignments(snapshots: [s1, s2], candidates: candidates)
        XCTAssertEqual(plan.count, 2)
        XCTAssertEqual(plan[0].snapshot.title, "Docs")
        XCTAssertEqual(plan[0].candidateIndex, 1)
        XCTAssertEqual(plan[1].snapshot.title, "Unmatched")
        XCTAssertEqual(plan[1].candidateIndex, 0)
    }

    func testUniqueNameAndSummaries() {
        XCTAssertEqual(SpaceScenarioCore.uniqueName("Desk", existing: ["Desk", "desk 2"]), "Desk 3")
        XCTAssertEqual(SpaceScenarioCore.uniqueName("   ", existing: []), "Scenario")

        let scenario = SpaceScenarioCore.Scenario(
            name: "Studio",
            displays: [
                SpaceScenarioCore.DisplaySnapshot(presetUUID: "1", name: "Main", width: 2560, height: 1440, isHiDPI: true, refreshRate: 60, originX: 0, originY: 0),
                SpaceScenarioCore.DisplaySnapshot(presetUUID: "2", name: "Side", width: 1920, height: 1080, isHiDPI: false, refreshRate: 60, originX: 2560, originY: 0)
            ],
            audioOutputUID: "usb-dac",
            audioOutputName: "Desk DAC",
            apps: [SpaceScenarioCore.AppSnapshot(bundleID: "com.apple.Terminal", name: "Terminal")]
        )
        let line = SpaceScenarioCore.summaryLine(for: scenario)
        XCTAssertTrue(line.contains("2 displays"))
        XCTAssertTrue(line.contains("Desk DAC"))
        XCTAssertTrue(line.contains("1 app"))

        let cfg = SpaceScenarioCore.Config(scenarios: [scenario], activeScenarioID: scenario.id)
        XCTAssertTrue(cfg.isActive)
        XCTAssertTrue(SpaceScenarioCore.statusSummary(config: cfg).contains("Studio"))
    }

    func testNormalizedOriginsShiftsWhenMainDisplayMissing() {
        let alreadyValid = [
            SpaceScenarioCore.DisplayOrigin(id: 1, x: 0, y: 0),
            SpaceScenarioCore.DisplayOrigin(id: 2, x: 2560, y: 0)
        ]
        XCTAssertEqual(SpaceScenarioCore.normalizedOrigins(alreadyValid), alreadyValid)

        let missingMain = [
            SpaceScenarioCore.DisplayOrigin(id: 2, x: 2560, y: 100),
            SpaceScenarioCore.DisplayOrigin(id: 3, x: 4480, y: 100)
        ]
        let normalized = SpaceScenarioCore.normalizedOrigins(missingMain)
        XCTAssertEqual(normalized, [
            SpaceScenarioCore.DisplayOrigin(id: 2, x: 0, y: 0),
            SpaceScenarioCore.DisplayOrigin(id: 3, x: 1920, y: 0)
        ])
    }
}
