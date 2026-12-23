import SwiftUI

struct AppUsageView: View {
    @ObservedObject private var service = AppUsageService.shared
    @State private var isDeleting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "App Usage", detail: "How long each app was in front. Saved only on this Mac, for 90 days.")
            AppUsageChart(log: service.log)
            HStack {
                if !service.isEnabled { Text("App Usage is off, so nothing is being counted.").font(.caption).foregroundStyle(.orange) }
                Spacer()
                Button("Delete All…") { isDeleting = true }.disabled(service.log.days.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 520, height: 560)
        .task {
            while !Task.isCancelled {
                service.refresh()
                try? await Task.sleep(for: .seconds(15))
            }
        }
        .confirmationDialog("Delete all app usage?", isPresented: $isDeleting) {
            Button("Delete All", role: .destructive) { service.deleteAll() }
        } message: { Text("This can't be undone.") }
    }
}

struct AppUsageChart: View {
    enum Span: Int, CaseIterable { case day = 1, week = 7, month = 30 }

    let log: UsageLog
    var today = Date()
    @State var span = Span.day
    @State private var hovered: Date?

    var body: some View {
        let dates = UsageLog.dates(span.rawValue, until: today), apps = log.apps(dates), total = apps.reduce(0) { $0 + $1.seconds }
        VStack(alignment: .leading, spacing: 14) {
            Picker("Show", selection: $span) {
                Text("Today").tag(Span.day)
                Text("7 Days").tag(Span.week)
                Text("30 Days").tag(Span.month)
            }
            .pickerStyle(.segmented).labelsHidden()
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: Self.text(hovered.map { log.total($0) } ?? total)).font(.title.weight(.semibold))
                if let hovered {
                    Text(hovered, format: .dateTime.weekday(.wide).month().day()).foregroundStyle(.secondary)
                } else if span != .day {
                    Text("\(Self.text(total / Double(max(1, dates.filter { log.total($0) > 0 }.count)))) a day").foregroundStyle(.secondary)
                }
            }
            if span != .day { days(dates) }
            if apps.isEmpty {
                Text("Nothing counted yet").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 10) { ForEach(apps.prefix(40), id: \.id) { row($0.id, $0.seconds, most: apps[0].seconds) } }
                        .padding(.trailing, 10)
                }
            }
        }
    }

    private func days(_ dates: [Date]) -> some View {
        let most = max(dates.map { log.total($0) }.max() ?? 0, 60)
        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(dates, id: \.self) { date in
                    let seconds = log.total(date)
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                            .fill(Color.accentColor.opacity(hovered == nil || hovered == date ? 1 : 0.4))
                            .frame(maxWidth: 24).frame(height: seconds > 0 ? max(2, 90 * seconds / most) : 0)
                    }
                    .frame(maxWidth: .infinity).frame(height: 90)
                    .contentShape(Rectangle())
                    .onHover { hovered = $0 ? date : hovered == date ? nil : hovered }
                    .accessibilityElement()
                    .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).month().day()))
                    .accessibilityValue(Text(verbatim: Self.text(seconds)))
                }
            }
            Rectangle().fill(.separator).frame(height: 1)
            HStack(spacing: 2) {
                if span == .week {
                    ForEach(dates, id: \.self) { Text($0, format: .dateTime.weekday(.abbreviated)).frame(maxWidth: .infinity) }
                } else if let first = dates.first, let last = dates.last {
                    Text(first, format: .dateTime.month().day())
                    Spacer()
                    Text(last, format: .dateTime.month().day())
                }
            }
            .font(.caption).foregroundStyle(.secondary).padding(.top, 4)
        }
    }

    private func row(_ id: String, _ seconds: Double, most: Double) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage())
                .resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(verbatim: AppName.of(id)).lineLimit(1)
                    Spacer()
                    Text(verbatim: Self.text(seconds)).monospacedDigit().foregroundStyle(.secondary)
                }
                GeometryReader { space in
                    UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3).fill(Color.accentColor)
                        .frame(width: max(2, space.size.width * seconds / most))
                }
                .frame(height: 6)
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func text(_ seconds: Double) -> String {
        if seconds > 0, seconds < 60 { return String(localized: "Under 1 min") }
        return Duration.seconds(60 * Int(seconds / 60)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

/// Settings > Everyday.
struct AppUsageRow: View {
    @ObservedObject private var service = AppUsageService.shared

    var body: some View {
        CenteredToggle(title: "App Usage", detail: Text("See how long you use each app every day. Saved only on this Mac."), isOn: $service.isEnabled)
        if service.isEnabled || !service.log.days.isEmpty {
            LabeledContent("Your Usage") { Button("Show…") { ToolWindow.shared.open("app-usage") } }.padding(.leading, 16)
        }
        if service.isEnabled { AppList(title: "Don't Count These Apps", apps: $service.skippedApps).padding(.leading, 16) }
    }
}
