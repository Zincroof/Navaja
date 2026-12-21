import XCTest

final class MeetingModeTests: XCTestCase {
    func testRestoreValuesOnlyRevertSettingsChangedByMeetingMode() {
        let start = Date(timeIntervalSince1970: 1_000)

        let changed = MeetingModeCore.Snapshot(
            wasKeepAwakeActive: false,
            wasGrayscaleEnabled: true,
            wasMicMuted: false,
            wasDesktopIconsVisible: true,
            startedAt: start,
            autoEndMinutes: 30
        )
        XCTAssertEqual(MeetingModeCore.restoreKeepAwakeValue(snapshot: changed), false)
        XCTAssertEqual(MeetingModeCore.restoreGrayscaleValue(snapshot: changed), true)
        XCTAssertEqual(MeetingModeCore.restoreMicMuteValue(snapshot: changed), false)
        XCTAssertEqual(MeetingModeCore.restoreDesktopIconsValue(snapshot: changed), true)
        XCTAssertEqual(
            MeetingModeCore.activeRestoreItems(for: changed),
            ["Sleep policy", "Grayscale filter", "Mic unmute", "Desktop icons"]
        )

        let alreadySet = MeetingModeCore.Snapshot(
            wasKeepAwakeActive: true,
            wasGrayscaleEnabled: false,
            wasMicMuted: nil,
            wasDesktopIconsVisible: nil,
            startedAt: start,
            autoEndMinutes: 0
        )
        XCTAssertNil(MeetingModeCore.restoreKeepAwakeValue(snapshot: alreadySet))
        XCTAssertNil(MeetingModeCore.restoreGrayscaleValue(snapshot: alreadySet))
        XCTAssertNil(MeetingModeCore.restoreMicMuteValue(snapshot: alreadySet))
        XCTAssertNil(MeetingModeCore.restoreDesktopIconsValue(snapshot: alreadySet))
        XCTAssertTrue(MeetingModeCore.activeRestoreItems(for: alreadySet).isEmpty)
    }

    func testRemainingSecondsAndFormatting() {
        let start = Date(timeIntervalSince1970: 0)
        XCTAssertNil(MeetingModeCore.remainingSeconds(from: start, autoEndMinutes: 0, now: start))
        XCTAssertEqual(
            MeetingModeCore.remainingSeconds(from: start, autoEndMinutes: 30, now: Date(timeIntervalSince1970: 60)),
            1_740
        )
        XCTAssertEqual(
            MeetingModeCore.remainingSeconds(from: start, autoEndMinutes: 1, now: Date(timeIntervalSince1970: 120)),
            0
        )
        XCTAssertEqual(MeetingModeCore.formatRemaining(125), "02:05")
        XCTAssertEqual(MeetingModeCore.formatRemaining(3_661), "1:01:01")
    }

    func testSummaryTagsAndValidation() {
        XCTAssertTrue(MeetingModeCore.isValidAutoEndMinutes(0))
        XCTAssertTrue(MeetingModeCore.isValidAutoEndMinutes(120))
        XCTAssertFalse(MeetingModeCore.isValidAutoEndMinutes(-5))
        XCTAssertFalse(MeetingModeCore.isValidAutoEndMinutes(300))

        var opts = MeetingModeCore.Options()
        opts.muteMicOnStart = true
        opts.autoEndMinutes = 45
        XCTAssertEqual(
            MeetingModeCore.summaryTags(for: opts),
            ["Keep awake", "Normal color", "Mute mic", "45m timer"]
        )
    }
}
