import XCTest

final class UsageLogTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .gmt
        return calendar
    }
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
    }

    func testAcrossMidnight() throws {
        var log = UsageLog()
        log.add("a", from: try date(22, 23, 50), to: try date(23, 0, 20), calendar: calendar)
        XCTAssertEqual(log.days, ["2026-12-22": ["a": 600], "2026-12-23": ["a": 1200]])
        log.add("a", from: try date(23, 5), to: try date(23, 4), calendar: calendar)
        XCTAssertEqual(log.total(try date(23, 9), calendar: calendar), 1200)
    }

    func testAppsAndDays() throws {
        var log = UsageLog()
        log.add("a", from: try date(22, 9), to: try date(22, 10), calendar: calendar)
        log.add("b", from: try date(23, 9), to: try date(23, 11), calendar: calendar)
        log.add("a", from: try date(23, 12), to: try date(23, 13), calendar: calendar)
        let week = UsageLog.dates(7, until: try date(23, 15), calendar: calendar)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.last, try date(23, 0))
        XCTAssertEqual(log.apps(week, calendar: calendar).map(\.id), ["a", "b"])
        XCTAssertEqual(log.apps([try date(23, 15)], calendar: calendar).map(\.seconds), [7200, 3600])
        log.remove("b")
        XCTAssertEqual(log.apps(week, calendar: calendar).map(\.id), ["a"])
    }

    func testClockChangeAndKeeping() throws {
        var log = UsageLog()
        // The day the clocks go back has 25 hours.
        log.add("a", from: try date(1, 0, month: 11), to: try date(2, 0, month: 11), calendar: calendar)
        XCTAssertEqual(log.total(try date(1, 12, month: 11), calendar: calendar), 25 * 3600)
        log.add("a", from: try date(23, 9), to: try date(23, 10), calendar: calendar)
        log.keep(30, until: try date(23, 12), calendar: calendar)
        XCTAssertEqual(Array(log.days.keys), ["2026-12-23"])
        XCTAssertEqual(try JSONDecoder().decode(UsageLog.self, from: JSONEncoder().encode(log)), log)
    }
}
