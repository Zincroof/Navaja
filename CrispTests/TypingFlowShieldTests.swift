import XCTest

final class TypingFlowShieldTests: XCTestCase {
    func testActivatesWhenSustainedCadenceMeetsThreshold() {
        let config = TypingFlowShieldConfig(isEnabled: true, keysPerSecondThreshold: 3.0, windowSeconds: 2.0, cooldownSeconds: 2.5)
        var tracker = TypingFlowTracker()
        // 3.0 keys/s * 2.0s = 6 keys required within 2 seconds.
        for i in 0..<5 {
            XCTAssertFalse(tracker.recordKeystroke(at: 100.0 + Double(i) * 0.25, config: config))
        }
        XCTAssertTrue(tracker.recordKeystroke(at: 101.25, config: config))
        XCTAssertTrue(tracker.isActive)
        XCTAssertEqual(tracker.keysPerSecond(at: 101.25, config: config), 3.0, accuracy: 0.001)
    }

    func testSlowTypingDoesNotTriggerShield() {
        let config = TypingFlowShieldConfig(isEnabled: true, keysPerSecondThreshold: 3.0, windowSeconds: 2.0, cooldownSeconds: 2.5)
        var tracker = TypingFlowTracker()
        // 1 key per second never reaches 6 keys in 2s.
        for i in 0..<10 {
            XCTAssertFalse(tracker.recordKeystroke(at: 10.0 + Double(i), config: config))
        }
        XCTAssertFalse(tracker.isActive)
    }

    func testCooldownHoldsActiveThenDeactivates() {
        let config = TypingFlowShieldConfig(isEnabled: true, keysPerSecondThreshold: 2.0, windowSeconds: 1.0, cooldownSeconds: 2.0)
        var tracker = TypingFlowTracker()
        XCTAssertFalse(tracker.recordKeystroke(at: 50.0, config: config))
        XCTAssertTrue(tracker.recordKeystroke(at: 50.2, config: config))

        // Still within 2.0s cooldown.
        XCTAssertTrue(tracker.evaluate(at: 51.9, config: config))
        // Past 2.0s cooldown.
        XCTAssertFalse(tracker.evaluate(at: 52.3, config: config))
        XCTAssertFalse(tracker.isActive)
    }

    func testResetClearsState() {
        let config = TypingFlowShieldConfig(isEnabled: true, keysPerSecondThreshold: 2.0, windowSeconds: 1.0, cooldownSeconds: 2.0)
        var tracker = TypingFlowTracker()
        _ = tracker.recordKeystroke(at: 1.0, config: config)
        _ = tracker.recordKeystroke(at: 1.1, config: config)
        XCTAssertTrue(tracker.isActive)
        tracker.reset()
        XCTAssertFalse(tracker.isActive)
        XCTAssertNil(tracker.lastKeystrokeAt)
    }

    func testStatusSummaryCoversStates() {
        XCTAssertEqual(TypingFlowTracker.statusSummary(isEnabled: false, isActive: false, hasPermission: false), "Off")
        XCTAssertEqual(TypingFlowTracker.statusSummary(isEnabled: true, isActive: false, hasPermission: false), "On · Needs Accessibility")
        XCTAssertEqual(TypingFlowTracker.statusSummary(isEnabled: true, isActive: false, hasPermission: true), "Armed · Waiting for fast typing")
        XCTAssertEqual(TypingFlowTracker.statusSummary(isEnabled: true, isActive: true, hasPermission: true), "Shield active · Typing in flow")
    }
}
