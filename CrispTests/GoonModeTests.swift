import XCTest

final class GoonModeTests: XCTestCase {
    func testHostExtractionAndSensitiveMatching() {
        XCTAssertEqual(GoonModeCore.extractHost(from: "https://www.Example.COM/path?q=1"), "www.example.com")
        XCTAssertEqual(GoonModeCore.extractHost(from: "sub.domain.org/test"), "sub.domain.org")
        XCTAssertNil(GoonModeCore.extractHost(from: "   "))

        XCTAssertTrue(GoonModeCore.matchesSensitiveHost("https://www.pornhub.com/view_video"))
        XCTAssertFalse(GoonModeCore.matchesSensitiveHost("https://notpornhub.example/page"))
        XCTAssertFalse(GoonModeCore.matchesSensitiveHost("https://github.com/Zincroof/Navaja"))
        XCTAssertTrue(GoonModeCore.matchesSensitiveHost("https://mycustomsite.example/page", customKeywords: ["mycustomsite"]))
        XCTAssertTrue(GoonModeCore.matchesSensitiveHost("https://sub.private.example/page", customKeywords: ["private.example"]))
        // Short tokens (<3 chars) are ignored to avoid false positives.
        XCTAssertFalse(GoonModeCore.matchesSensitiveHost("https://github.com/Zincroof/Navaja", customKeywords: ["gi"]))
    }

    func testNormalizeCustomKeywordsAndClampDimLevel() {
        XCTAssertEqual(
            GoonModeCore.normalizeCustomKeywords("Foo, bar, foo, ab, BAZ\nqux"),
            ["foo", "bar", "baz", "qux"]
        )
        XCTAssertEqual(GoonModeCore.clampDimLevel(-0.5), 0.0)
        XCTAssertEqual(GoonModeCore.clampDimLevel(0.45), 0.45)
        XCTAssertEqual(GoonModeCore.clampDimLevel(1.2), 0.85)
    }

    func testHeadphonesClassification() {
        XCTAssertTrue(GoonModeCore.isHeadphonesOutput(transportType: 1, bluetooth: 1, bluetoothLE: 2, usb: 3, airPlay: 4, builtIn: 5, dataSource: nil))
        XCTAssertTrue(GoonModeCore.isHeadphonesOutput(transportType: 3, bluetooth: 1, bluetoothLE: 2, usb: 3, airPlay: 4, builtIn: 5, dataSource: nil))
        XCTAssertTrue(GoonModeCore.isHeadphonesOutput(
            transportType: 5,
            bluetooth: 1, bluetoothLE: 2, usb: 3, airPlay: 4, builtIn: 5,
            dataSource: GoonModeCore.builtInHeadphoneDataSource
        ))
        XCTAssertFalse(GoonModeCore.isHeadphonesOutput(
            transportType: 5,
            bluetooth: 1, bluetoothLE: 2, usb: 3, airPlay: 4, builtIn: 5,
            dataSource: 0x6973_706B // 'ispk'
        ))
    }

    func testRestoreAndHiddenSearchMatch() {
        let changed = GoonModeCore.Snapshot(
            previousDimLevels: ["d1": 0.1],
            wasOutputMuted: false,
            wasMicMuted: false,
            didMuteOutput: true,
            didMuteMic: true,
            triggeredByAutoDetect: true
        )
        XCTAssertEqual(GoonModeCore.restoreOutputMuteValue(snapshot: changed), false)
        XCTAssertEqual(GoonModeCore.restoreMicMuteValue(snapshot: changed), false)

        let untouched = GoonModeCore.Snapshot(
            previousDimLevels: [:],
            wasOutputMuted: false,
            wasMicMuted: false,
            didMuteOutput: false,
            didMuteMic: false,
            triggeredByAutoDetect: false
        )
        XCTAssertNil(GoonModeCore.restoreOutputMuteValue(snapshot: untouched))
        XCTAssertNil(GoonModeCore.restoreMicMuteValue(snapshot: untouched))

        let alreadyMuted = GoonModeCore.Snapshot(
            previousDimLevels: [:],
            wasOutputMuted: true,
            wasMicMuted: true,
            didMuteOutput: false,
            didMuteMic: false,
            triggeredByAutoDetect: false
        )
        XCTAssertNil(GoonModeCore.restoreOutputMuteValue(snapshot: alreadyMuted))
        XCTAssertNil(GoonModeCore.restoreMicMuteValue(snapshot: alreadyMuted))

        XCTAssertTrue(GoonModeCore.isHiddenSearchMatch("goon"))
        XCTAssertTrue(GoonModeCore.isHiddenSearchMatch("GoonMode"))
        XCTAssertTrue(GoonModeCore.isHiddenSearchMatch("discreet"))
        XCTAssertFalse(GoonModeCore.isHiddenSearchMatch("game"))

        XCTAssertEqual(GoonModeCore.formatElapsed(0), "00:00")
        XCTAssertEqual(GoonModeCore.formatElapsed(125), "02:05")
        XCTAssertEqual(GoonModeCore.formatElapsed(3_661), "1:01:01")
    }

    func testSessionStatsAggregateWithoutShortNoise() {
        var stats = GoonModeCore.SessionStats()
        stats.recordSession(durationSeconds: 3)
        XCTAssertEqual(stats.sessionCount, 0)

        stats.recordSession(durationSeconds: 120)
        stats.recordSession(durationSeconds: 300)
        XCTAssertEqual(stats.sessionCount, 2)
        XCTAssertEqual(stats.totalSeconds, 420)
        XCTAssertEqual(stats.longestSeconds, 300)
        XCTAssertEqual(stats.lastDurationSeconds, 300)
        XCTAssertEqual(stats.averageSeconds, 210)
    }

    func testKonamiSequenceTriggerAndExtraUpRecovery() {
        var tracker = GoonModeCore.KonamiTracker()
        let code: [UInt16] = [126, 126, 125, 125, 123, 124, 123, 124, 11, 0]
        // Extra leading Up arrow should still match cleanly.
        XCTAssertFalse(tracker.feed(keyCode: 126))
        for (idx, key) in code.enumerated() {
            let fired = tracker.feed(keyCode: key)
            XCTAssertEqual(fired, idx == code.count - 1)
        }
        // Reset check: random key does not trigger.
        XCTAssertFalse(tracker.feed(keyCode: 49))
    }
}
