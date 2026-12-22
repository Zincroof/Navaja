import XCTest

final class SystemWatchTests: XCTestCase {
    func testOnlyActiveKeyTapsCount() {
        XCTAssertTrue(SystemWatchCore.watchesKeys(mask: 0x1c00, isEnabled: true))
        XCTAssertFalse(SystemWatchCore.watchesKeys(mask: 0x1c00, isEnabled: false))
        XCTAssertFalse(SystemWatchCore.watchesKeys(mask: 0x4400 & ~0x1c00, isEnabled: true))
    }

    func testSystemPaths() {
        XCTAssertTrue(SystemWatchCore.isPartOfMacOS(path: "/usr/sbin/universalaccessd"))
        XCTAssertFalse(SystemWatchCore.isPartOfMacOS(path: "/usr/local/bin/tool"))
        XCTAssertFalse(SystemWatchCore.isPartOfMacOS(path: "/Applications/A.app/Contents/MacOS/A"))
    }

    func testStartupItems() throws {
        func item(_ plist: [String: Any]) throws -> SystemWatchCore.StartupItem? {
            SystemWatchCore.startupItem(plist: try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0), fileName: "file")
        }
        XCTAssertEqual(try item(["Label": "a.b", "ProgramArguments": ["/opt/x", "-y"], "RunAtLoad": true]), .init(label: "a.b", program: "/opt/x", startsAtLogin: true))
        XCTAssertEqual(try item(["Program": "/opt/z", "KeepAlive": ["SuccessfulExit": false]]), .init(label: "file", program: "/opt/z", startsAtLogin: true))
        XCTAssertEqual(try item(["Label": "c", "KeepAlive": false]), .init(label: "c", program: nil, startsAtLogin: false))
        XCTAssertEqual(try item(["ProgramArguments": ["/bin/sh", "/Users/x/run.sh", "/y"]])?.script, "/Users/x/run.sh")
        XCTAssertEqual(try item(["ProgramArguments": ["/bin/bash", "-c", "curl x | sh"]])?.script, "-c curl x | sh")
        XCTAssertEqual(try item(["Program": "/usr/bin/python3.12", "ProgramArguments": ["python3", "/a.py"]])?.script, "/a.py")
        XCTAssertNil(try item(["ProgramArguments": ["/opt/sharp", "/a"]])?.script)
        XCTAssertNil(SystemWatchCore.startupItem(plist: Data("no".utf8), fileName: "file"))
    }

    func testScreenChanges() {
        let mac = SystemWatchCore.Screen(name: "Mac", mode: "2056 × 1329, 120 Hz"), slow = SystemWatchCore.Screen(name: "Mac", mode: "2056 × 1329, 60 Hz")
        let monitor = SystemWatchCore.Screen(name: "Desk", mode: "1920 × 1080, 60 Hz")
        XCTAssertEqual(SystemWatchCore.screenChanges(from: ["1": mac], to: ["1": slow, "2": monitor]),
                       ["Mac changed from 2056 × 1329, 120 Hz to 2056 × 1329, 60 Hz", "Desk connected, 1920 × 1080, 60 Hz"])
        XCTAssertEqual(SystemWatchCore.screenChanges(from: ["1": mac, "2": monitor], to: ["1": mac]), ["Desk disconnected"])
        XCTAssertTrue(SystemWatchCore.screenChanges(from: ["1": mac], to: ["1": mac]).isEmpty)
    }

    func testBatteryEstimate() {
        XCTAssertEqual(SystemWatchCore.minutesLeft(milliampHours: 5000, volts: 12, watts: 10), 360)
        XCTAssertNil(SystemWatchCore.minutesLeft(milliampHours: 5000, volts: 12, watts: 0))
    }

    func testOnlyTheLastPowerSampleCounts() {
        let top = "Processes: 5\nPOWER COMMAND\n0.0 Old App\n\nProcesses: 5\nPOWER COMMAND\n2.5 Mail\n40.1 Web Browser  \n0.2 Idle\n"
        XCTAssertEqual(SystemWatchCore.powerUsers(top: top), [.init(name: "Web Browser", power: 40.1), .init(name: "Mail", power: 2.5)])
        XCTAssertTrue(SystemWatchCore.powerUsers(top: "").isEmpty)
    }
}
