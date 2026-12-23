import XCTest

final class ProcessListTests: XCTestCase {
    private let text = """
        1     0   0.1  20000   1:00.50 /sbin/launchd
      100   501  20.0 100000   0:10.00 /Applications/My App.app/Contents/MacOS/My App
      101   501  30.0 200000   0:20.00 /Applications/My App.app/Contents/Frameworks/My App Helper.app/Contents/MacOS/My App Helper
      102   501   5.0  50000   0:05.00 /System/Library/Frameworks/WebKit.framework/XPCServices/Web.xpc/Contents/MacOS/Web
      103   501   1.0   1000   0:01.00 /opt/homebrew/bin/node
      104   501   2.0   1000   0:02.00 /opt/homebrew/bin/node
      105   501   0.0   1000   0:00.00 -zsh
      106    88   9.0   1000 177:02.85 /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer
      107   501   3.0   1000   0:02.00 /System/Applications/Mail.app/Contents/MacOS/Mail
    broken line
    """

    func testReading() {
        let all = ProcessList.read(text)
        XCTAssertEqual(all.map(\.pid), [1, 100, 101, 102, 103, 104, 105, 106, 107])
        XCTAssertEqual(all[1].path, "/Applications/My App.app/Contents/MacOS/My App")
        XCTAssertEqual(all[1].memory, 100_000 * 1024)
        XCTAssertEqual(all[7].time, 177 * 60 + 2.85, accuracy: 0.001)
        XCTAssertEqual(ProcessList.seconds("1-02:03:04"), 93_784)
        XCTAssertNil(ProcessList.seconds("x"))
    }

    func testGrouping() throws {
        let items = ProcessList.items(ProcessList.read(text), before: [100: 9, 101: 21], elapsed: 2, me: 501, own: 105, helps: [102: 100])
        let app = try XCTUnwrap(items.first { $0.name == "My App" })
        XCTAssertEqual(app.pids, [100, 101, 102])
        // 1 second in 2 for the app. The time of 101 went back, so its average counts.
        XCTAssertEqual(app.cpu, 50 + 30 + 5, accuracy: 0.001)
        XCTAssertEqual(app.memory, 350_000 * 1024)
        XCTAssertTrue(app.isApp)
        XCTAssertFalse(app.isProtected)
        XCTAssertEqual(items.filter { $0.name == "node" }.map(\.pids.count), [1, 1])
        XCTAssertEqual(Set(items.filter(\.isProtected).map(\.name)), ["launchd", "WindowServer", "zsh"])
        XCTAssertEqual(items.first { $0.name == "Mail" }?.isProtected, false)
        let alone = ProcessList.items(ProcessList.read(text), before: [:], elapsed: 0, me: 501, own: 1)
        XCTAssertEqual(alone.first { $0.name == "Web" }?.isProtected, true)
    }

    func testPartsOfMacOS() {
        for yes in ["/System/Library/CoreServices/Finder.app", "/usr/libexec/x", "/sbin/launchd"] { XCTAssertTrue(ProcessList.isPartOfMacOS(yes), yes) }
        for no in ["/System/Applications/Mail.app", "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app", "/usr/bin/python3", "/Applications/A.app"] { XCTAssertFalse(ProcessList.isPartOfMacOS(no), no) }
    }

    func testMeanings() {
        XCTAssertNotNil(ProcessList.meaning("/System/Library/Frameworks/CoreServices.framework/Support/mds_stores"))
        XCTAssertNil(ProcessList.meaning("/opt/homebrew/bin/mds"))
        XCTAssertNil(ProcessList.meaning("/usr/libexec/unheardofd"))
    }

    func testMainProgramFirst() {
        let swapped = "  50 501 0 1 0:00.00 /Applications/A.app/Contents/Helpers/B.app/Contents/MacOS/B\n  60 501 0 1 0:00.00 /Applications/A.app/Contents/MacOS/A"
        XCTAssertEqual(ProcessList.items(ProcessList.read(swapped), before: [:], elapsed: 0, me: 501, own: 1).first?.pids, [60, 50])
    }

    func testPorts() {
        let ports = ProcessList.ports([(9, "node", ["[::1]:3000", "127.0.0.1:3000", "*:80"]), (8, "x", ["127.0.0.1:3000", "*:*", "nothing", "*:70000"]), (7, "y", ["127.0.0.1:5000", "192.168.1.5:5000"])])
        XCTAssertEqual(ports.map(\.number), [80, 3000, 3000, 5000])
        XCTAssertEqual(ports.map(\.pid), [9, 8, 9, 7])
        XCTAssertEqual(ports.map(\.isOpen), [true, false, false, true])
    }
}
