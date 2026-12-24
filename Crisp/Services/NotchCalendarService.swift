import AppKit
import EventKit

/// Today's and tomorrow's events for the notch. Reads them when the page opens, and never changes any.
@MainActor
final class NotchCalendarService: ObservableObject {
    static let shared = NotchCalendarService()

    struct Event: Identifiable, Sendable, Equatable {
        let id: String
        let title: String
        let start: Date, end: Date
        let isAllDay: Bool
        /// Red, green and blue of its calendar.
        let color: [Double]
        let link: URL?
    }

    @Published private(set) var events: [Event]?
    @Published private(set) var access = EKEventStore.authorizationStatus(for: .event)

    private init() {}

    var isAllowed: Bool { access == .fullAccess }
    /// macOS asks only once. After a no it is up to System Settings.
    var canAsk: Bool { access == .notDetermined || access == .writeOnly }

    func ask() async {
        if canAsk { _ = try? await EKEventStore().requestFullAccessToEvents() }
        access = EKEventStore.authorizationStatus(for: .event)
        await load()
    }

    func load() async {
        access = EKEventStore.authorizationStatus(for: .event)
        guard isAllowed else { events = nil; return }
        events = await Task.detached(priority: .userInitiated) { Self.read(now: Date()) }.value
    }

    private nonisolated static func read(now: Date) -> [Event] {
        let store = EKEventStore(), calendar = Calendar.current
        guard let end = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { event in event.status != .canceled && event.endDate > now && !(event.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined } }
            .sorted { ($0.startDate, $0.title ?? "") < ($1.startDate, $1.title ?? "") }.prefix(12).enumerated()
            .map { index, event in
                let color = (event.calendar?.cgColor).flatMap(NSColor.init(cgColor:))?.usingColorSpace(.sRGB)
                return Event(id: "\(index) \(event.eventIdentifier ?? "")", title: event.title ?? "", start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                             color: color.map { [$0.redComponent, $0.greenComponent, $0.blueComponent] } ?? [0.5, 0.5, 0.5],
                             link: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]))
            }
    }
}
