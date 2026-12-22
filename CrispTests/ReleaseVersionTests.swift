import XCTest

final class ReleaseVersionTests: XCTestCase {
    func testTheRunningBetaIsNotAnUpdate() {
        XCTAssertFalse(ReleaseVersion.isNewer(tag: "v0.2.0-beta.1", than: "0.2.0"))
        XCTAssertFalse(ReleaseVersion.isNewer(tag: "v0.1.0-beta.1", than: "0.2.0"))
    }

    func testANewerReleaseIsAnUpdate() {
        XCTAssertTrue(ReleaseVersion.isNewer(tag: "v0.10.0-beta.1", than: "0.9.0"))
        XCTAssertTrue(ReleaseVersion.isNewer(tag: "0.2.1", than: "0.2.0"))
        XCTAssertEqual(ReleaseVersion.number(fromTag: "v1.0.0"), "1.0.0")
    }
}
