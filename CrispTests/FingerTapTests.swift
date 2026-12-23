import XCTest

final class FingerTapTests: XCTestCase {
    private func hand(_ count: Int, moved: Double = 0) -> [FingerTap.Finger] {
        (0..<count).map { .init(id: Int32($0), x: 0.3 + 0.1 * Double($0) + moved, y: 0.5) }
    }

    /// Reports 10 ms apart; true if any of them completed a tap.
    private func plays(_ reports: [[FingerTap.Finger]], apart: Double = 0.01) -> Bool {
        var tap = FingerTap()
        return reports.enumerated().map { tap.add($1, at: 100 + Double($0) * apart) }.contains(true)
    }

    func testThreeFingersTap() {
        XCTAssertTrue(plays([hand(3), hand(3), []]))
        // Fingers never land or leave at the same moment.
        XCTAssertTrue(plays([hand(1), hand(2), hand(3), hand(3, moved: 0.01), hand(2, moved: 0.01), hand(1), []]))
    }

    func testOthersDoNot() {
        XCTAssertFalse(plays([hand(2), hand(2), []]))
        XCTAssertFalse(plays([hand(3), hand(4), hand(3), []]))
        XCTAssertFalse(plays([hand(3), hand(3, moved: 0.05), hand(3, moved: 0.1), []]), "a swipe")
        XCTAssertFalse(plays([hand(3), hand(3, moved: 0.05), hand(3), []]), "there and back")
        XCTAssertFalse(plays([hand(3), hand(3), []], apart: 0.3), "resting")
        XCTAssertFalse(plays([[], []]))
        // One finger after another, never three at once.
        XCTAssertFalse(plays([[hand(3)[0]], [hand(3)[1]], [hand(3)[2]], []]))
    }

    func testStartsAfresh() {
        var tap = FingerTap()
        _ = tap.add(hand(4), at: 1)
        XCTAssertFalse(tap.add([], at: 1.1))
        _ = tap.add(hand(3), at: 2)
        XCTAssertTrue(tap.add([], at: 2.1))
        XCTAssertFalse(tap.add([], at: 2.2))
    }
}
