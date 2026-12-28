import XCTest

final class GamerPackTests: XCTestCase {
    func testStickDeadzoneAndResponseCurves() {
        let linear = GamerPackCore.StickTuning(deadzone: 0.10, outerThreshold: 1.0, curve: .linear, sensitivity: 1.0)
        // Inside deadzone -> (0, 0)
        let inside = GamerPackCore.applyStickTuning(x: 0.05, y: 0.05, tuning: linear)
        XCTAssertEqual(inside.x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(inside.y, 0.0, accuracy: 0.0001)

        // Halfway between deadzone (0.1) and 1.0 is 0.55 -> normalized 0.5
        let mid = GamerPackCore.applyStickTuning(x: 0.55, y: 0.0, tuning: linear)
        XCTAssertEqual(mid.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(mid.y, 0.0, accuracy: 0.001)

        // Precision curve softens mid-deflection; aggressive boosts it
        let precision = GamerPackCore.StickTuning(deadzone: 0.10, outerThreshold: 1.0, curve: .precision, sensitivity: 1.0)
        let aggressive = GamerPackCore.StickTuning(deadzone: 0.10, outerThreshold: 1.0, curve: .aggressive, sensitivity: 1.0)
        let midPrec = GamerPackCore.applyStickTuning(x: 0.55, y: 0.0, tuning: precision)
        let midAgg = GamerPackCore.applyStickTuning(x: 0.55, y: 0.0, tuning: aggressive)
        XCTAssertLessThan(midPrec.x, mid.x)
        XCTAssertGreaterThan(midAgg.x, mid.x)
    }

    func testBatteryLightbarColors() {
        XCTAssertEqual(GamerPackCore.batteryColor(level: 0.10), .red)
        XCTAssertEqual(GamerPackCore.batteryColor(level: 0.35), .amber)
        XCTAssertEqual(GamerPackCore.batteryColor(level: 0.85), .green)
    }

    func testExitGuardShortcutFiltering() {
        let cfg = GamerPackCore.ExitGuardConfig(isEnabled: true, blockCmdQ: true, blockCmdH: true, blockCmdTab: false, fullscreenOnly: true)
        // Fullscreen Cmd+Q blocked
        XCTAssertTrue(GamerPackCore.shouldBlockShortcut(keyCode: GamerPackCore.keyCodeQ, hasCommand: true, hasOption: false, hasControl: false, isFullscreen: true, config: cfg))
        // Windowed Cmd+Q allowed when fullscreenOnly is true
        XCTAssertFalse(GamerPackCore.shouldBlockShortcut(keyCode: GamerPackCore.keyCodeQ, hasCommand: true, hasOption: false, hasControl: false, isFullscreen: false, config: cfg))
        // Cmd+Tab not enabled -> allowed
        XCTAssertFalse(GamerPackCore.shouldBlockShortcut(keyCode: GamerPackCore.keyCodeTab, hasCommand: true, hasOption: false, hasControl: false, isFullscreen: true, config: cfg))
        // Extra modifier (Cmd+Opt+Q) -> allowed
        XCTAssertFalse(GamerPackCore.shouldBlockShortcut(keyCode: GamerPackCore.keyCodeQ, hasCommand: true, hasOption: true, hasControl: false, isFullscreen: true, config: cfg))
    }

    func testKnownGameCachePathsAndSummary() {
        let paths = GamerPackCore.knownGameCachePaths(homePath: "/Users/test/")
        XCTAssertEqual(paths.count, 4)
        XCTAssertTrue(paths.allSatisfy { $0.path.hasPrefix("/Users/test/Library/") })

        var cfg = GamerPackCore.Config()
        XCTAssertTrue(GamerPackCore.statusSummary(config: cfg, connectedCount: 0).contains("crosshair"))
        cfg.isEnabled = true
        cfg.crosshair.isEnabled = true
        cfg.exitGuard.isEnabled = true
        let summary = GamerPackCore.statusSummary(config: cfg, connectedCount: 1)
        XCTAssertTrue(summary.contains("1 controller"))
        XCTAssertTrue(summary.contains("Crosshair"))
        XCTAssertTrue(summary.contains("Exit Guard"))
    }
}
