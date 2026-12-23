import Foundation

/// Seconds each app was used, by day.
struct UsageLog: Codable, Equatable {
    /// "2026-12-23" to bundle identifier to seconds.
    private(set) var days: [String: [String: Double]] = [:]

    static func key(_ date: Date, _ calendar: Calendar) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    /// Time across midnight goes to both days.
    mutating func add(_ app: String, from start: Date, to end: Date, calendar: Calendar = .current) {
        var start = start
        while start < end {
            guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: start)) else { return }
            let stop = min(next, end)
            days[Self.key(start, calendar), default: [:]][app, default: 0] += stop.timeIntervalSince(start)
            start = stop
        }
    }

    /// The last days up to today, the oldest first.
    static func dates(_ count: Int, until today: Date, calendar: Calendar = .current) -> [Date] {
        (0..<count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: today)) }
    }

    mutating func keep(_ count: Int, until today: Date, calendar: Calendar = .current) {
        let kept = Set(Self.dates(count, until: today, calendar: calendar).map { Self.key($0, calendar) })
        // A day ahead of today comes from another time zone.
        days = days.filter { kept.contains($0.key) || $0.key > Self.key(today, calendar) }
    }

    func total(_ date: Date, calendar: Calendar = .current) -> Double { days[Self.key(date, calendar)]?.values.reduce(0, +) ?? 0 }

    /// The most used first.
    func apps(_ dates: [Date], calendar: Calendar = .current) -> [(id: String, seconds: Double)] {
        var sums: [String: Double] = [:]
        for date in dates { sums.merge(days[Self.key(date, calendar)] ?? [:], uniquingKeysWith: +) }
        return sums.map { (id: $0.key, seconds: $0.value) }.sorted { $0.seconds == $1.seconds ? $0.id < $1.id : $0.seconds > $1.seconds }
    }

    mutating func remove(_ app: String) {
        for day in days.keys { days[day]?[app] = nil }
        days = days.filter { !$0.value.isEmpty }
    }
}
