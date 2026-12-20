import XCTest

final class DayNightTests: XCTestCase {
    private var utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private func assertSun(_ latitude: Double, _ longitude: Double, _ noon: String, up: String, down: String) {
        let place = GeoPlace(name: "", latitude: latitude, longitude: longitude)!
        guard case .rises(let rise, let set) = SunTimes.on(date(noon), at: place) else { XCTAssertTrue(false); return }
        XCTAssertLessThan(abs(rise.timeIntervalSince(date(up))), 180)
        XCTAssertLessThan(abs(set.timeIntervalSince(date(down))), 180)
    }

    func testSunTimes() {
        assertSun(51.51, -0.13, "2026-06-21T12:00:00Z", up: "2026-06-21T03:43:00Z", down: "2026-06-21T20:21:00Z")
        assertSun(40.71, -74.01, "2026-12-20T17:00:00Z", up: "2026-12-20T12:17:00Z", down: "2026-12-20T21:32:00Z")
        let tromso = GeoPlace(name: "", latitude: 69.65, longitude: 18.96)!
        XCTAssertEqual(SunTimes.on(date("2026-06-21T11:00:00Z"), at: tromso), .alwaysUp)
        XCTAssertEqual(SunTimes.on(date("2026-12-21T11:00:00Z"), at: tromso), .alwaysDown)
    }

    func testSetTimesIncludingPastMidnight() {
        var settings = DayNightSettings()
        settings.schedule = .times
        var phase = settings.phase(at: date("2026-12-20T03:00:00Z"), calendar: utc)
        XCTAssertTrue(phase.isNight)
        XCTAssertEqual(phase.next, date("2026-12-20T07:00:00Z"))
        settings.nightStart = 60  // night from 01:00
        phase = settings.phase(at: date("2026-12-20T00:30:00Z"), calendar: utc)
        XCTAssertFalse(phase.isNight)
        XCTAssertEqual(phase.next, date("2026-12-20T01:00:00Z"))
    }

    func testPolarNightIsOneLongNight() {
        var settings = DayNightSettings()
        settings.schedule = .sun
        settings.place = GeoPlace(name: "", latitude: 69.65, longitude: 18.96)
        let phase = settings.phase(at: date("2026-12-21T12:00:00Z"), calendar: utc)
        XCTAssertTrue(phase.isNight)
        XCTAssertNil(phase.next)
    }

    func testWarmthGlidesAndThenRests() {
        var settings = DayNightSettings()
        settings.schedule = .times
        settings.warmthOn = true
        XCTAssertEqual(settings.warmth(at: date("2026-12-20T12:00:00Z"), calendar: utc).kelvin, 6500)
        let start = settings.warmth(at: date("2026-12-20T20:00:00Z"), calendar: utc)
        XCTAssertEqual(start.kelvin.rounded(), 6500)
        XCTAssertLessThan(start.next!.timeIntervalSince(date("2026-12-20T20:00:00Z")), 60)
        let middle = settings.warmth(at: date("2026-12-20T20:22:00Z"), calendar: utc).kelvin
        XCTAssertLessThan(middle, 4700)
        XCTAssertLessThan(4200, middle)
        let after = settings.warmth(at: date("2026-12-20T20:45:00Z"), calendar: utc)
        XCTAssertEqual(after.kelvin, 3400)
        XCTAssertEqual(after.next, date("2026-12-21T07:00:00Z"))
        settings.schedule = .manual
        XCTAssertEqual(settings.warmth(at: date("2026-12-20T12:00:00Z"), calendar: utc).kelvin, 3400)
        XCTAssertNil(settings.warmth(at: date("2026-12-20T12:00:00Z"), calendar: utc).next)
    }

    func testFactors() {
        XCTAssertEqual(WarmthFactors(kelvin: 6500), WarmthFactors())
        let warm = WarmthFactors(kelvin: 3400)
        XCTAssertEqual(warm.red, 1)
        XCTAssertLessThan(warm.blue, warm.green)
        XCTAssertEqual(WarmthFactors(kelvin: 1900).blue, 0)
    }

    func testPlaces() {
        let list = CityList(table: "# c\nGB\t+513030-0000731\tEurope/London\nUS\t+340308-1181434\tAmerica/Los_Angeles\tPacific\nAD\t+4230+00131\tEurope/Andorra",
                            country: { $0 == "US" ? "United States" : nil })
        XCTAssertEqual(list.matches("los an").map(\.name), ["Los Angeles, United States"])
        XCTAssertEqual(list.place(inZone: "Europe/London")?.latitude, 51.51)
        XCTAssertEqual(list.place(inZone: "Europe/London")?.longitude, -0.13)
        XCTAssertEqual(list.matches("an").map(\.name), ["Andorra", "Los Angeles, United States"])
        XCTAssertEqual(GeoPlace(coordinates: "51.5, -0.13")?.longitude, -0.13)
        XCTAssertNil(GeoPlace(coordinates: "95, 10"))
        XCTAssertNil(GeoPlace(coordinates: "New York"))
    }
}
