import Foundation

/// A spot on Earth, for sunrise and sunset. Kept to two decimals, about a kilometre.
struct GeoPlace: Codable, Equatable {
    var name: String
    var latitude: Double
    var longitude: Double
    /// Came from macOS, so it is looked up again after a time zone change.
    var isDetected = false

    init?(name: String, latitude: Double, longitude: Double, isDetected: Bool = false) {
        guard abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        self.name = name
        self.latitude = (latitude * 100).rounded() / 100
        self.longitude = (longitude * 100).rounded() / 100
        self.isDetected = isDetected
    }

    /// "51.5, -0.13", or nil if the text is something else.
    init?(coordinates text: String) {
        let parts = text.split(whereSeparator: { $0 == "," || $0 == " " })
        guard parts.count == 2, let latitude = Double(parts[0]), let longitude = Double(parts[1]) else { return nil }
        self.init(name: String(format: "%.2f, %.2f", latitude, longitude), latitude: latitude, longitude: longitude)
    }
}

/// The cities in the Mac's own time zone table, so finding one needs no network.
struct CityList {
    struct City: Equatable {
        let zone: String
        let place: GeoPlace
    }

    let cities: [City]

    init(table: String, country: (String) -> String?) {
        cities = table.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\t")
            guard !line.hasPrefix("#"), fields.count >= 3, let last = fields[2].split(separator: "/").last,
                  let (latitude, longitude) = Self.coordinates(String(fields[1])) else { return nil }
            let city = last.replacingOccurrences(of: "_", with: " ")
            let name = country(String(fields[0])).map { "\(city), \($0)" } ?? city
            return GeoPlace(name: name, latitude: latitude, longitude: longitude)
                .map { City(zone: String(fields[2]), place: $0) }
        }
    }

    static let system = CityList(
        table: (try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) ?? "",
        country: { Locale.current.localizedString(forRegionCode: $0) })

    /// Names that start with the text first.
    func matches(_ text: String, limit: Int = 5) -> [GeoPlace] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let found = cities.map(\.place).filter { $0.name.range(of: text, options: options) != nil }
        let first = found.filter { $0.name.range(of: text, options: options.union(.anchored)) != nil }
        return Array((first + found.filter { !first.contains($0) }).prefix(limit))
    }

    func place(inZone zone: String) -> GeoPlace? { cities.first { $0.zone == zone }?.place }

    /// ISO 6709: +DDMM+DDDMM or +DDMMSS+DDDMMSS.
    private static func coordinates(_ text: String) -> (Double, Double)? {
        guard let split = text.dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }) else { return nil }
        func degrees(_ part: Substring, _ width: Int) -> Double? {
            let digits = part.dropFirst()
            guard digits.count == width + 2 || digits.count == width + 4,
                  let whole = Double(digits.prefix(width)),
                  let minutes = Double(digits.dropFirst(width).prefix(2)) else { return nil }
            let seconds = Double(digits.dropFirst(width + 2)) ?? 0
            return (whole + minutes / 60 + seconds / 3600) * (part.first == "-" ? -1 : 1)
        }
        guard let latitude = degrees(text[..<split], 2), let longitude = degrees(text[split...], 3) else { return nil }
        return (latitude, longitude)
    }
}

/// Sunrise and sunset by the standard sunrise equation, good to a couple of minutes.
enum SunTimes: Equatable {
    case rises(Date, sets: Date)
    case alwaysUp, alwaysDown

    /// For the solar day whose noon is nearest to `noon`.
    static func on(_ noon: Date, at place: GeoPlace) -> SunTimes {
        func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
        let epoch = 2_451_545.0, unix = 2_440_587.5
        let west = -place.longitude / 360
        let day = (noon.timeIntervalSince1970 / 86_400 + unix - epoch - west).rounded() + west
        let anomaly = rad((357.5291 + 0.98560028 * day).truncatingRemainder(dividingBy: 360))
        let centre = 1.9148 * sin(anomaly) + 0.02 * sin(2 * anomaly) + 0.0003 * sin(3 * anomaly)
        let longitude = anomaly + rad(centre + 180 + 102.9372)
        let transit = epoch + day + 0.0053 * sin(anomaly) - 0.0069 * sin(2 * longitude)
        let sinTilt = sin(longitude) * sin(rad(23.4397))
        let latitude = rad(place.latitude)
        // -0.833 degrees: the sun's upper edge, seen through the atmosphere.
        let cosHour = (sin(rad(-0.833)) - sin(latitude) * sinTilt) / (cos(latitude) * cos(asin(sinTilt)))
        guard cosHour.isFinite, cosHour <= 1 else { return .alwaysDown }
        guard cosHour >= -1 else { return .alwaysUp }
        let half = acos(cosHour) / (2 * .pi)
        func date(_ julian: Double) -> Date { Date(timeIntervalSince1970: (julian - unix) * 86_400) }
        return .rises(date(transit - half), sets: date(transit + half))
    }
}

struct DayNightSettings: Codable, Equatable {
    enum Schedule: String, Codable, CaseIterable { case manual, times, sun }

    var schedule = Schedule.manual
    /// Minutes after midnight.
    var dayStart = 7 * 60
    var nightStart = 20 * 60
    var place: GeoPlace?

    var warmthOn = false
    var dayKelvin = 6500.0
    var nightKelvin = 3400.0
    var fadeMinutes = 45.0

    var switchesAppearance = false
    var switchesWallpaper = false
    var dayWallpaper: String?
    var nightWallpaper: String?

    static let kelvinRange = 1900.0...6500.0
    /// For `fadeMinutes`: the warmth follows the sun the whole day instead of changing over.
    static let allDay = -1.0

    struct Change: Equatable {
        let date: Date
        let isNight: Bool
    }

    struct Phase: Equatable {
        let isNight: Bool
        /// When it began and ends; nil for a manual schedule.
        var since: Date?
        var next: Date?
    }

    /// Manual is always "night": with no schedule, warmth shows its night setting while on.
    func phase(at now: Date, calendar: Calendar = .current) -> Phase {
        let changes = changes(around: now, calendar: calendar)
        guard let current = changes.last(where: { $0.date <= now }) else { return Phase(isNight: true) }
        return Phase(isNight: current.isNight, since: current.date, next: changes.first { $0.date > now }?.date)
    }

    /// Yesterday to the day after tomorrow, without changes that change nothing.
    private func changes(around now: Date, calendar: Calendar) -> [Change] {
        var all: [Change] = []
        for offset in -1...2 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { continue }
            switch schedule {
            case .manual: return []
            case .times:
                for (minutes, isNight) in [(dayStart, false), (nightStart, true)] {
                    if let date = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) {
                        all.append(Change(date: date, isNight: isNight))
                    }
                }
            case .sun:
                guard let place else { return [] }
                switch SunTimes.on(day.addingTimeInterval(43_200), at: place) {
                case .rises(let up, let down): all += [Change(date: up, isNight: false), Change(date: down, isNight: true)]
                case .alwaysUp: all.append(Change(date: day, isNight: false))
                case .alwaysDown: all.append(Change(date: day, isNight: true))
                }
            }
        }
        return all.sorted { $0.date < $1.date }.reduce(into: []) { kept, change in
            if kept.last?.isNight != change.isNight { kept.append(change) }
        }
    }

    /// The colour temperature now, and when it next needs setting. It glides after each
    /// change in equal steps of warmth (mired), each too small to see.
    func warmth(at now: Date, calendar: Calendar = .current) -> (kelvin: Double, next: Date?) {
        guard warmthOn else { return (6500, nil) }
        let phase = phase(at: now, calendar: calendar)
        let target = phase.isNight ? nightKelvin : dayKelvin
        if fadeMinutes == Self.allDay, !phase.isNight, let since = phase.since, let end = phase.next {
            return daylight(at: now, from: since, to: end)
        }
        guard let since = phase.since, fadeMinutes > 0 else { return (target, phase.next) }
        let fade = fadeMinutes * 60, elapsed = now.timeIntervalSince(since)
        guard elapsed < fade else { return (target, phase.next) }
        let start = 1e6 / (phase.isNight ? dayKelvin : nightKelvin), end = 1e6 / target
        let steps = max(1, (abs(end - start) / 2).rounded(.up))
        let step = (elapsed / fade * steps).rounded(.down)
        let next = since.addingTimeInterval(fade * (step + 1) / steps)
        return (1e6 / (start + (end - start) * step / steps), min(next, phase.next ?? next))
    }

    /// The night's warmth at both ends of the day and the day's at noon. It changes fastest
    /// near the ends, as daylight does: two hours from sunset a quarter of the way.
    private func daylight(at now: Date, from start: Date, to end: Date) -> (kelvin: Double, next: Date?) {
        let length = end.timeIntervalSince(start), day = 1e6 / dayKelvin, night = 1e6 / nightKelvin
        let steps = max(1, (abs(night - day) / 2).rounded(.up))
        let passed = min(1, max(0, now.timeIntervalSince(start) / length)), isMorning = passed < 0.5
        let share = pow(1 - sin(.pi * passed), 2)
        let step = (share * steps).rounded()
        /// Just after the share is reached, before or after noon, so that it is never rounded back.
        func date(_ share: Double, morning: Bool) -> Date {
            let part = asin(1 - share.squareRoot()) / .pi
            return start.addingTimeInterval(length * (morning ? part : 1 - part) + 1)
        }
        let next: Date
        if isMorning, step > 0 {
            next = date((step - 0.5) / steps, morning: true)
        } else {
            next = step + 0.5 >= steps ? end : date((step + 0.5) / steps, morning: false)
        }
        return (1e6 / (day + (night - day) * step / steps), min(end, max(next, now.addingTimeInterval(1))))
    }
}

/// Colour temperature as a share of red, green and blue (Tanner Helland's fit), 6500 K = 1, 1, 1.
struct WarmthFactors: Equatable {
    var red = 1.0, green = 1.0, blue = 1.0

    init() {}

    init(kelvin: Double) {
        guard kelvin < 6500 else { return }
        func channels(_ kelvin: Double) -> (Double, Double) {
            let t = kelvin / 100
            let green = 0.390081579 * log(t) - 0.631841444
            let blue = t <= 19 ? 0 : 0.543206789 * log(t - 10) - 1.196254089
            return (min(1, max(0, green)), min(1, max(0, blue)))
        }
        let white = channels(6500), warm = channels(max(1000, kelvin))
        green = min(1, warm.0 / white.0)
        blue = min(1, warm.1 / white.1)
    }
}
