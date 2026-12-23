import XCTest

final class AppUpdatesTests: XCTestCase {
    private func app(_ version: String?, _ build: String? = nil, file: String = "A", id: String = "com.maker.a", feed: URL? = nil) -> AppUpdates.App {
        AppUpdates.App(path: "/Applications/\(file).app", bundleID: id, version: version, build: build, feed: feed)
    }

    func testVersions() {
        let cases: [(String, String?, String?, Bool?)] = [
            ("162.0.2", "162.0.1", nil, true), ("1.10", "1.9", nil, true), ("1.9", "1.10", nil, false), ("2.0", "2", nil, false),
            ("10.0.0.4893", "9.9.0", nil, true), ("9.9.0.4893", "9.9.0", nil, false), ("27.1.0-58756", "27.0.0", "58597", true), ("27.1.0-58756", "27.1.0", "1", false),
            ("20250330", "release-20250330", nil, false), ("6.1,1791918634,98a", nil, "6.1", false), ("4.3.9,147", "4.3.9", "147", false),
            ("1.101.68.0,201.68", "158.1.100.62", "200.62", true), ("1.101.68.0,200.62", "158.1.100.62", "200.62", false),
            ("2.0,27a5f49", "3.0", "1.1.1", false), ("10023,a3", "4.1.5", nil, nil), ("10023,a3", "4.1.5", "10020", true), ("abc", "1", nil, nil), ("1", nil, nil, nil)
        ]
        for (latest, version, build, expected) in cases { XCTAssertEqual(AppUpdates.isNewer(latest, than: app(version, build)), expected, "\(latest) \(version ?? "-")") }
        XCTAssertEqual(AppUpdates.change(from: app("162.0.1"), to: "162.0.2,5").from, "162.0.1")
        XCTAssertEqual(AppUpdates.change(from: app("162.0.1"), to: "162.0.2,5").to, "162.0.2")
        XCTAssertNil(AppUpdates.change(from: app("158.1.100.62", "200.62"), to: "1.101.68.0,201.68").from)
        XCTAssertNil(AppUpdates.numbers("99999999999999999999999"))
        XCTAssertTrue(AppUpdates.runs("14.2", on: [14, 2, 0]))
        XCTAssertFalse(AppUpdates.runs("27", on: [26, 4]))
        XCTAssertTrue(AppUpdates.runs(nil, on: [26]))
    }

    private let list = Data("""
    [{"token":"fire","version":"3","url":"https://a.test/3.dmg","homepage":"http://a.test","auto_updates":true,"artifacts":[{"app":["Fire.app"]},{"zap":[{"trash":["~/Library/Preferences/org.fire.fire.plist"]}]}],"depends_on":{"macos":{}},
      "variations":{"tahoe":{"version":"2.5"}}},
     {"token":"fire@beta","version":"4b1","artifacts":[{"app":["Fire.app"]}]},
     {"token":"other-fire","version":"9","artifacts":[{"app":["Fire.app"]},{"uninstall":[{"quit":"net.other.fire"}]}]},
     {"token":"pkg","version":"5","artifacts":[{"pkg":["x.pkg"]},{"uninstall":[{"pkgutil":"com.maker.pkg"}]}],"depends_on":null},
     {"token":"new","version":"2","artifacts":[{"app":["New.app"]}],"depends_on":{"macos":{">=":["27"]}}},
     {"token":"renamed","version":"2","artifacts":[{"app":["Old.app",{"target":"Shown.app"}]}]},
     {"token":"always","version":"latest","artifacts":[{"app":["Always.app"]}]}]
    """.utf8)

    func testMatching() {
        let fire = app("2", file: "Fire", id: "org.fire.Fire"), apps = [fire, app("4", file: "Package", id: "com.maker.pkg"), app("1", file: "New"), app("1", file: "Shown"), app("1", file: "Always")]
        let found = AppUpdates.matches(list, for: apps, owned: [], system: [26, 1], tag: "arm64_tahoe")
        XCTAssertEqual(found[fire.path]?.version, "3")
        XCTAssertEqual(found[fire.path]?.updatesItself, true)
        XCTAssertNil(found[fire.path]?.website)
        XCTAssertEqual(found["/Applications/Package.app"]?.source, .homebrew("pkg"))
        XCTAssertEqual(found["/Applications/Shown.app"]?.version, "2")
        XCTAssertNil(found["/Applications/New.app"])
        XCTAssertNil(found["/Applications/Always.app"])
        XCTAssertEqual(AppUpdates.matches(list, for: apps, owned: [], system: [27, 0], tag: "golden_gate")["/Applications/New.app"]?.version, "2")
        XCTAssertEqual(AppUpdates.matches(list, for: [fire], owned: ["fire@beta"], system: [26], tag: nil)[fire.path]?.version, "4b1")
        XCTAssertEqual(AppUpdates.matches(list, for: [fire], owned: [], system: [26], tag: "tahoe")[fire.path]?.version, "2.5")
        XCTAssertTrue(AppUpdates.matches(Data("x".utf8), for: apps, owned: [], system: [26], tag: nil).isEmpty)
        XCTAssertNil(AppUpdates.identifier("/Applications/Fire.app"))
        XCTAssertNil(AppUpdates.identifier("com.apple.finder.plist"))
    }

    func testStore() throws {
        let url = try XCTUnwrap(AppUpdates.storeURL(["a.b.c", "d.e.f"], country: "CA"))
        XCTAssertEqual(url.absoluteString, "https://itunes.apple.com/lookup?bundleId=a.b.c,d.e.f&entity=desktopSoftware&country=ca")
        let answer = Data(#"{"resultCount":2,"results":[{"bundleId":"a.b.c","version":"2","trackViewUrl":"https://apps.apple.com/ca/app/id1","minimumOsVersion":"13.0"},{"bundleId":"d.e.f","version":"3","minimumOsVersion":"27.0"}]}"#.utf8)
        XCTAssertEqual(AppUpdates.store(answer, system: [26]).mapValues(\.version), ["a.b.c": "2"])
    }

    func testFeed() {
        let xml = Data("""
        <?xml version="1.0"?><rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
        <item><sparkle:version>9</sparkle:version><enclosure url="https://a.test/9.zip" sparkle:shortVersionString="1.9"/></item>
        <item><sparkle:version>10</sparkle:version><sparkle:shortVersionString>1.10</sparkle:shortVersionString><enclosure url="https://a.test/10.zip"/>
          <sparkle:deltas><enclosure url="https://a.test/d.delta" sparkle:deltaFrom="9"/></sparkle:deltas></item>
        <item><sparkle:version>11</sparkle:version><sparkle:channel>beta</sparkle:channel><enclosure url="https://a.test/11.zip"/></item>
        <item><sparkle:version>12</sparkle:version><sparkle:minimumSystemVersion>30</sparkle:minimumSystemVersion></item></channel></rss>
        """.utf8)
        let latest = AppUpdates.feed(xml, system: [26])
        XCTAssertEqual(latest?.version, "1.10,10")
        XCTAssertEqual(latest?.download?.absoluteString, "https://a.test/10.zip")
        XCTAssertNil(AppUpdates.feed(Data("<html>".utf8), system: [26]))
    }
}
