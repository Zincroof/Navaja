import XCTest

final class CleaningPlanTests: XCTestCase {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func testWhenItIsDue() {
        var plan = CleaningPlan()
        let now = date("2026-12-23T15:00:00Z")
        XCTAssertNil(plan.next(now: now, calendar: calendar))
        plan.isOn = true
        XCTAssertEqual(plan.next(now: now, calendar: calendar), now)
        plan.lastRun = now
        XCTAssertEqual(plan.next(now: now, calendar: calendar), date("2026-12-30T09:00:00Z"))
        plan.every = .day
        XCTAssertEqual(plan.next(now: now, calendar: calendar), date("2026-12-24T09:00:00Z"))
        plan.every = .month
        XCTAssertEqual(plan.next(now: now, calendar: calendar), date("2027-01-23T09:00:00Z"))
        // The Mac was off, or its clock was wrong.
        XCTAssertEqual(plan.next(now: date("2027-05-01T12:00:00Z"), calendar: calendar), date("2027-05-01T12:00:00Z"))
        XCTAssertEqual(plan.next(now: date("2026-01-01T00:00:00Z"), calendar: calendar), date("2026-01-01T00:00:00Z"))
        plan.kinds = []
        XCTAssertNil(plan.next(now: now, calendar: calendar))
    }

    func testBadAgeFromAFile() {
        var plan = CleaningPlan(); plan.days = -5
        XCTAssertEqual(plan.checked.days, 30)
        plan.days = 90
        XCTAssertEqual(plan.checked.days, 90)
    }

    func testOnlyWhatIsInTheFolderMayGo() throws {
        let files = FileManager.default, top = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let downloads = top.appendingPathComponent("Downloads"), other = top.appendingPathComponent("Other")
        for folder in [downloads.appendingPathComponent("Sub"), other] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer { try? files.removeItem(at: top) }
        for file in [downloads.appendingPathComponent("a.dmg"), downloads.appendingPathComponent("Sub/b.dmg"), other.appendingPathComponent("c.dmg")] { try Data([1]).write(to: file) }
        try files.createSymbolicLink(at: downloads.appendingPathComponent("link.dmg"), withDestinationURL: other.appendingPathComponent("c.dmg"))
        try files.createSymbolicLink(at: downloads.appendingPathComponent("Away"), withDestinationURL: other)
        func may(_ path: String) -> Bool { CleaningPlan.mayMove(downloads.appendingPathComponent(path), from: [downloads]) }
        XCTAssertTrue(may("a.dmg"))
        for no in ["link.dmg", "Away", "Away/c.dmg", "Sub/b.dmg", "../Other/c.dmg", "../Other", "..", ".", "missing.dmg"] { XCTAssertFalse(may(no), no) }
        XCTAssertFalse(CleaningPlan.mayMove(downloads, from: [downloads]))
        XCTAssertFalse(CleaningPlan.mayMove(URL(fileURLWithPath: "/"), from: [downloads]))
    }

    func testWhoSavedIt() {
        XCTAssertEqual(ChatFiles.savedBy("0083;65a1b2c3;Google\\x20Chrome;1234"), "Google Chrome")
        XCTAssertNil(ChatFiles.savedBy("0083;65a1b2c3;;1234"))
        XCTAssertNil(ChatFiles.savedBy("0083"))
        XCTAssertEqual(ChatFiles.app(savedBy: "WhatsApp"), "WhatsApp")
        XCTAssertEqual(ChatFiles.app(savedBy: "Telegram Desktop"), "Telegram")
        XCTAssertEqual(ChatFiles.app(savedBy: "com.apple.MobileSMS"), "Messages")
        for other in ["Firefox", "Outline", "LineageApp", "Slacker", "Preview", "Elementary", "Signal2", ""] { XCTAssertNil(ChatFiles.app(savedBy: other), other) }
    }

    func testByName() {
        XCTAssertEqual(ChatFiles.app(file: "WhatsApp Image 2026-01-02 at 10.11.12.jpeg", folder: "Downloads"), "WhatsApp")
        XCTAssertEqual(ChatFiles.app(file: "photo.jpg", folder: "Telegram Desktop"), "Telegram")
        XCTAssertNil(ChatFiles.app(file: "WhatsApp Image notes.txt", folder: "Downloads"))
        XCTAssertNil(ChatFiles.app(file: "WhatsApp.dmg", folder: "Downloads"))
    }
}
