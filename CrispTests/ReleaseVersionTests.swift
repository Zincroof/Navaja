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

    func testNewestCountsEarlyVersionsAndSkipsDrafts() {
        let json = """
        [{"tag_name":"v0.9.0","draft":true,"html_url":"https://github.com/a"},
         {"tag_name":"v0.3.0-alpha.1","prerelease":true,"html_url":"https://github.com/b"},
         {"tag_name":"v0.10.0-alpha.1","prerelease":true,"html_url":"https://github.com/c"},
         {"tag_name":"nightly","html_url":"https://github.com/d"}]
        """
        let newest = ReleaseVersion.newest(inReleases: Data(json.utf8))
        XCTAssertEqual(newest?.tag, "v0.10.0-alpha.1")
        XCTAssertEqual(newest?.page?.absoluteString, "https://github.com/c")
        XCTAssertNil(ReleaseVersion.newest(inReleases: Data("[]".utf8)))
        XCTAssertNil(ReleaseVersion.newest(inReleases: Data("{}".utf8)))
        let other = ReleaseVersion.newest(inReleases: Data(#"[{"tag_name":"v1","html_url":"https://example.com/x"}]"#.utf8))
        XCTAssertNil(other?.page)
    }
}
