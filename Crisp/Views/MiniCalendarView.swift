import SwiftUI

/// Compact Itsycal-style month calendar view with zero Calendar permissions and zero timers.
struct MiniCalendarView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var displayedMonth: Date = Calendar.current.date(
        from: Calendar.current.dateComponents([.year, .month], from: Date())
    ) ?? Date()
    @AppStorage("navaja.miniCalendar.showWeeks") private var showWeekNumbers = false

    private let calendar = Calendar.current
    private let columnsCount = 7

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(monthTitle)
                    .font(.headline)
                Spacer()
                Button {
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left").frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("Previous month").accessibilityLabel("Previous month")

                Button("Today") {
                    displayedMonth = startOfMonth(for: Date())
                }
                .controlSize(.small)

                Button {
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right").frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("Next month").accessibilityLabel("Next month")
            }

            HStack(spacing: 4) {
                if showWeekNumbers {
                    Text("W")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 24)
                }
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            VStack(spacing: 4) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 4) {
                        if showWeekNumbers {
                            Text(weekNumber(for: week))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(width: 24)
                        }
                        ForEach(week) { cell in
                            Text("\(cell.day)")
                                .font(.caption.monospacedDigit().weight(cell.isToday ? .bold : .regular))
                                .foregroundStyle(cell.isToday ? Color.white : (cell.isInMonth ? Color.primary : Color.secondary.opacity(0.45)))
                                .frame(maxWidth: .infinity)
                                .frame(height: 24)
                                .background(
                                    Circle()
                                        .fill(cell.isToday ? Color.accentColor : Color.clear)
                                )
                        }
                    }
                }
            }

            // Every month takes six rows, so the arrows stay under the pointer.
            .frame(height: 6 * 24 + 5 * 4, alignment: .top)

            Divider()

            HStack {
                Toggle("Week numbers", isOn: $showWeekNumbers)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private struct DayCell: Identifiable {
        let id: Date
        let date: Date
        let day: Int
        let isInMonth: Bool
        let isToday: Bool
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: displayedMonth)
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return (0..<7).map { symbols[($0 + first) % 7] }
    }

    private var weeks: [[DayCell]] {
        let start = startOfMonth(for: displayedMonth)
        let weekday = calendar.component(.weekday, from: start)
        let leadingOffset = (weekday - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leadingOffset, to: start) else {
            return []
        }

        let today = Date()
        let currentMonth = calendar.component(.month, from: start)
        var result: [[DayCell]] = []
        for weekIndex in 0..<6 {
            var row: [DayCell] = []
            for dayIndex in 0..<columnsCount {
                let offset = weekIndex * 7 + dayIndex
                guard let date = calendar.date(byAdding: .day, value: offset, to: gridStart) else { continue }
                let inMonth = calendar.component(.month, from: date) == currentMonth
                let day = calendar.component(.day, from: date)
                row.append(DayCell(
                    id: date,
                    date: date,
                    day: day,
                    isInMonth: inMonth,
                    isToday: calendar.isDate(date, inSameDayAs: today)
                ))
            }
            if weekIndex == 5, row.allSatisfy({ !$0.isInMonth }) {
                break
            }
            result.append(row)
        }
        return result
    }

    private func weekNumber(for week: [DayCell]) -> String {
        guard let target = week.first?.date else { return "" }
        return "\(calendar.component(.weekOfYear, from: target))"
    }

    private func startOfMonth(for date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    private func shiftMonth(by delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = startOfMonth(for: next)
        }
    }
}
