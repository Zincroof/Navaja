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

    func testNetworkUse() {
        let text = """
        ,state,bytes_in,bytes_out,
        launchd.1,,0,0,
        tcp6 ::1.8021<->*.*,Listen,,,
        tcp4 127.0.0.1:8021<->*:*,Listen,,,
        My, App 2.0.77,,10,20,
        tcp4 10.0.0.2:61028<->17.1.2.3:5223,Established,7123,12822,
        tcp6 2001:db8::5.50000<->2001:db8::1.443,Established,1,1,
        udp4 10.0.0.2:5000<->17.1.2.4:443,,1,1,
        udp4 *:5353<->*:*,,1,1,
        tcp4 127.0.0.1:5000<->127.0.0.1:6000,Established,1,1,
        tcp4 10.0.0.2:61030<->17.1.2.9:80,TimeWait,1,1,
        server.88,,0,0,
        tcp4 *:3000<->*:*,Listen,,,
        tcp6 *.3000<->*.*,Listen,,,
        """
        XCTAssertEqual(SystemWatchCore.networkUse(nettop: text), [
            .init(pid: 77, remotes: ["17.1.2.3", "2001:db8::1", "17.1.2.4"], openPorts: []),
            .init(pid: 88, remotes: [], openPorts: [3000])
        ])
        XCTAssertTrue(SystemWatchCore.networkUse(nettop: "tcp4 1.1.1.1:1<->2.2.2.2:2,Established,1,1,\nno").isEmpty)
    }

    func testLidOpenings() {
        let log = """
        2026-12-18 11:16:37 -0500 Assertions          \tPID 378(powerd) Created UserIsActive "com.apple.powermanagement.lidopen" 00:00:00  id:0x1
        2026-12-18 11:16:38 -0500 Assertions          \tPID 378(powerd) Created UserIsActive "com.apple.powermanagement.lidopen" 00:00:00  id:0x2
        2026-12-18 11:18:37 -0500 Assertions          \tPID 378(powerd) TimedOut UserIsActive "com.apple.powermanagement.lidopen" 00:02:00  id:0x1
        2026-12-22 22:51:56 +0100 Assertions          \tPID 371(powerd) Created UserIsActive "com.apple.powermanagement.lidopen" 00:00:00  id:0x3
        """
        let dates = SystemWatchCore.lidOpenings(log: log), format = ISO8601DateFormatter()
        XCTAssertEqual(dates.map { format.string(from: $0) }, ["2026-12-22T21:51:56Z", "2026-12-18T16:16:37Z"])
        XCTAssertTrue(SystemWatchCore.lidOpenings(log: "").isEmpty)
    }

    func testAddedLibraries() {
        func added(_ inside: Bool, _ signed: Bool, apple: Bool = false, same: Bool = false) -> Bool {
            SystemWatchCore.isAddedLibrary(isInsideApp: inside, isSigned: signed, isApple: apple, sameDeveloper: same)
        }
        XCTAssertFalse(added(true, true))
        XCTAssertTrue(added(true, false))
        XCTAssertTrue(added(false, true))
        XCTAssertFalse(added(false, true, same: true))
        XCTAssertFalse(added(false, true, apple: true))
        XCTAssertTrue(SystemWatchCore.isSystemLibrary("/usr/lib/dyld"))
        XCTAssertFalse(SystemWatchCore.isSystemLibrary("/usr/local/lib/a.dylib"))
        XCTAssertEqual(SystemWatchCore.appBundle(of: "/Applications/A.app/Contents/Helper.app/Contents/MacOS/H"), "/Applications/A.app")
        XCTAssertNil(SystemWatchCore.appBundle(of: "/usr/local/bin/tool"))
    }
}
