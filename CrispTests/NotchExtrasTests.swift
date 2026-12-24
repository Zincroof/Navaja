import XCTest

final class NotchExtrasTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testTimer() {
        var timer = NotchTimer(seconds: 300, now: now)
        XCTAssertEqual(timer.clock(at: now), "5:00")
        XCTAssertEqual(timer.clock(at: now + 0.4), "5:00")
        XCTAssertEqual(timer.clock(at: now + 299.5), "0:01")
        XCTAssertEqual(timer.remaining(at: now + 900), 0)
        timer.toggle(at: now + 100)
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.remaining(at: now + 5000), 200)
        timer.add(60, at: now + 5000)
        XCTAssertEqual(timer.remaining(at: now + 5000), 260)
        timer.toggle(at: now + 5000)
        XCTAssertEqual(timer.remaining(at: now + 5060), 200)
        timer.add(60, at: now + 5060)
        XCTAssertEqual(timer.clock(at: now + 5060), "4:20")
    }

    func testTimerLimits() throws {
        XCTAssertEqual(NotchTimer(seconds: -5, now: now).length, 1)
        XCTAssertEqual(NotchTimer(seconds: 1e9, now: now).length, NotchTimer.longest)
        // The clock was set back.
        XCTAssertEqual(NotchTimer(seconds: 60, now: now).remaining(at: now - 1e7), NotchTimer.longest)
        XCTAssertEqual(NotchTimer(seconds: 3599, now: now).shortClock(at: now), "59:59")
        XCTAssertEqual(NotchTimer(seconds: 5400, now: now).shortClock(at: now), "90m")
        let timer = NotchTimer(seconds: 60, now: now)
        XCTAssertEqual(try JSONDecoder().decode(NotchTimer.self, from: JSONEncoder().encode(timer)), timer)
    }

    func testMeetingLinks() {
        XCTAssertEqual(MeetingLink.find(in: [nil, "Room 4", "Join: https://us02web.zoom.us/j/123?pwd=x\nBye"])?.host, "us02web.zoom.us")
        XCTAssertEqual(MeetingLink.find(in: ["https://example.com/agenda https://meet.google.com/abc-defg-hij"])?.path, "/abc-defg-hij")
        for bad in ["http://zoom.us/j/1", "https://zoom.us.evil.com/j/1", "https://evilzoom.us/j/1", "https://zoom.us@evil.com/j/1", "https://user:pw@zoom.us/j/1",
                    "file:///Applications", "zoommtg://zoom.us/join", "https://evil.com/?u=https://zoom.us", "javascript:alert(1)", ""] {
            XCTAssertNil(MeetingLink.find(in: [bad]), bad)
        }
    }

    func testSwipe() {
        func swipe(_ steps: [(Double, Double)]) -> [NotchSwipe.Direction] { var one = NotchSwipe(); return steps.compactMap { one.move($0.0, $0.1) } }
        XCTAssertEqual(swipe([(-20, 2), (-30, 1), (-200, 0)]), [.left])
        XCTAssertEqual(swipe([(50, 0)]), [.right])
        XCTAssertEqual(swipe([(3, 25), (0, 25)]), [.down])
        XCTAssertEqual(swipe([(0, -60)]), [.up])
        XCTAssertEqual(swipe([(20, 20), (-10, 5)]), [])
        XCTAssertEqual(swipe([(60, 60)]), [])
    }

    func testBatteries() {
        let json = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"AirPods Pro":{"device_batteryLevelCase":"5%","device_batteryLevelLeft":"80%","device_batteryLevelRight":"71%"}},{"WH-1000XM4":{"device_batteryLevelMain":"40%"}},{"Mouse":{"device_minorType":"Mouse"}}],"device_not_connected":[{"Old":{"device_batteryLevelMain":"9%"}}]}]}"#.utf8)
        XCTAssertEqual(DeviceBattery.headphones(json), ["AirPods Pro": 71, "WH-1000XM4": 40])
        XCTAssertEqual(DeviceBattery.headphones(Data("nonsense".utf8)), [:])
        XCTAssertEqual(DeviceBattery.headphones(Data(#"{"SPBluetoothDataType":[{"device_connected":"x"}]}"#.utf8)), [:])
        let all = DeviceBattery.merge(["Magic Mouse": 55, "Odd": 300], ["AirPods Pro": 71, "Magic Mouse": 10])
        XCTAssertEqual(all, [DeviceBattery(name: "Magic Mouse", percent: 55), DeviceBattery(name: "AirPods Pro", percent: 71)])
        XCTAssertEqual(all.map(\.symbol), ["computermouse", "airpods"])
    }

    func testDownloadNames() {
        func name(_ text: String) -> String { DownloadName.final(URL(fileURLWithPath: "/d/" + text)).lastPathComponent }
        XCTAssertEqual(name("a.zip.download"), "a.zip")
        XCTAssertEqual(name("a.zip.crdownload"), "a.zip")
        XCTAssertEqual(name("a.zip"), "a.zip")
    }
}
