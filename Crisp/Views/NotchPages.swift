import SwiftUI

/// Beside the notch while it is open: the pages on the left, device batteries on the right.
struct NotchTopBar: View {
    let notchWidth: Double
    @ObservedObject private var service = NotchService.shared

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                if service.pages.count > 1 {
                    ForEach(service.pages) { page in
                        Button { service.page = page } label: {
                            Image(systemName: page.symbol(showsMedia: service.showsMedia)).font(.system(size: 12, weight: .medium)).frame(width: 27, height: 22)
                                .foregroundStyle(.white.opacity(service.current == page ? 1 : 0.5))
                                .background(.white.opacity(service.current == page ? 0.18 : 0), in: Capsule()).contentShape(Capsule())
                        }
                        .buttonStyle(.plain).help(Text(page.title)).accessibilityLabel(Text(page.title))
                        .accessibilityAddTraits(service.current == page ? .isSelected : [])
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: notchWidth)
            HStack(spacing: 8) {
                ForEach(service.batteries.prefix(2)) { device in
                    HStack(spacing: 3) {
                        Image(systemName: device.symbol).font(.system(size: 11))
                        Text(verbatim: "\(device.percent)%").font(.system(size: 11)).monospacedDigit()
                    }
                    .foregroundStyle(device.percent <= 20 ? .red : .white.opacity(0.75))
                    .help(Text(verbatim: "\(device.name) \(device.percent)%"))
                    .accessibilityElement().accessibilityLabel(Text(verbatim: device.name)).accessibilityValue(Text(verbatim: "\(device.percent)%"))
                }
            }
            .lineLimit(1).fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

extension NotchPage {
    var title: LocalizedStringKey {
        switch self {
        case .home: "Media and Files"
        case .music: "Lyrics and Up Next"
        case .calendar: "Calendar"
        case .timers: "Timers"
        case .downloads: "Downloads"
        case .notifications: "Notifications"
        case .watch: "Watch an Area"
        case .pet: "Notch Pet"
        }
    }
    func symbol(showsMedia: Bool) -> String {
        switch self {
        case .home: showsMedia ? "music.note" : "tray"
        case .music: "quote.bubble"
        case .calendar: "calendar"
        case .timers: "timer"
        case .downloads: "arrow.down.circle"
        case .notifications: "bell"
        case .watch: "eye"
        case .pet: "pawprint.fill"
        }
    }
}

struct NotchNote: View {
    let text: LocalizedStringKey
    var body: some View { Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity) }
}

struct RoundButton: View {
    let symbol: String
    let name: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28).background(.white.opacity(0.12), in: Circle())
        }
        .buttonStyle(.plain).help(Text(name)).accessibilityLabel(Text(name))
    }
}

struct PillButton: View {
    let title: Text
    var isStrong = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            title.font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, 11).frame(height: 26)
                .foregroundStyle(isStrong ? .black : .white).background(isStrong ? .white : .white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain).fixedSize()
    }
}

struct NotchTimersView: View {
    @ObservedObject private var service = NotchTimerService.shared
    @State private var minutes = 20

    var body: some View {
        VStack(spacing: 8) {
            ForEach(service.timers) { row($0) }
            if service.timers.isEmpty { NotchNote(text: "Choose how long") }
            Spacer(minLength: 0)
            if service.timers.count < NotchTimerService.most {
                HStack(spacing: 6) {
                    ForEach([5, 10, 25], id: \.self) { value in PillButton(title: Text("\(value) min")) { service.start(minutes: value) } }
                    Spacer(minLength: 4)
                    RoundButton(symbol: "minus", name: "Shorter") { minutes = max(1, minutes - (minutes > 30 ? 5 : 1)) }.buttonRepeatBehavior(.enabled)
                    Text("\(minutes) min").font(.system(size: 12)).monospacedDigit().frame(width: 52)
                    RoundButton(symbol: "plus", name: "Longer") { minutes = min(180, minutes + (minutes >= 30 ? 5 : 1)) }.buttonRepeatBehavior(.enabled)
                    PillButton(title: Text("Start"), isStrong: true) { service.start(minutes: minutes) }
                }
            }
        }
        .padding(.vertical, 10)
    }

    private func row(_ timer: NotchTimer) -> some View {
        HStack(spacing: 8) {
            TimelineView(.animation(minimumInterval: 1, paused: !timer.isRunning)) { context in
                Text(verbatim: timer.clock(at: context.date)).font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white.opacity(timer.isRunning ? 1 : 0.5))
            }
            Text("of \(NowPlaying.clock(timer.length))").font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            PillButton(title: Text("+1 min")) { service.addMinute(timer) }
            RoundButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", name: timer.isRunning ? "Pause" : "Resume") { service.toggle(timer) }
            RoundButton(symbol: "xmark", name: "Stop") { service.remove(timer) }
        }
        .frame(height: 32)
    }
}

struct NotchCalendarView: View {
    @ObservedObject private var service = NotchCalendarService.shared

    var body: some View {
        Group {
            if !service.isAllowed {
                VStack(spacing: 10) {
                    Text("Navaja needs access to your calendars to show them here. It only reads them.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    PillButton(title: service.canAsk ? Text("Allow…") : Text("Open System Settings…"), isStrong: true) {
                        if service.canAsk { Task { await service.ask() } } else { Self.openSettings() }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let events = service.events {
                if events.isEmpty {
                    NotchNote(text: "Nothing today or tomorrow")
                } else {
                    ScrollView(showsIndicators: false) { VStack(spacing: 2) { ForEach(events) { NotchEventRow(event: $0) } }.padding(.vertical, 8) }
                }
            } else { NotchNote(text: "Looking…") }
        }
        .task { await service.load() }
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
    }
}

struct NotchEventRow: View {
    let event: NotchCalendarService.Event

    var body: some View {
        HStack(spacing: 9) {
            Capsule().fill(Color(red: event.color[0], green: event.color[1], blue: event.color[2])).frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                when.font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            if let link = event.link {
                PillButton(title: Text("Join"), isStrong: event.start.timeIntervalSinceNow < 600) { NSWorkspace.shared.open(link) }.help(Text(verbatim: link.host ?? ""))
            }
        }
        .frame(height: 34)
    }

    private var when: Text {
        let isToday = event.start <= Date() || Calendar.current.isDateInToday(event.start)
        if event.isAllDay { return isToday ? Text("Today, all day") : Text("Tomorrow, all day") }
        if event.start <= Date() { return Text("Now, until \(event.end.formatted(date: .omitted, time: .shortened))") }
        let times = "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))"
        return isToday ? Text(verbatim: times) : Text("Tomorrow, \(times)")
    }
}

struct NotchDownloadsView: View {
    @ObservedObject private var service = NotchDownloadsService.shared

    var body: some View {
        if service.active.isEmpty && service.done.isEmpty {
            NotchNote(text: "No downloads right now")
        } else {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(service.active) { one in NotchDownloadRow(download: one) }
                    ForEach(service.done, id: \.self) { file in
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).frame(width: 18)
                            Text(verbatim: file.lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 6)
                            RoundButton(symbol: "magnifyingglass", name: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                        }
                        .frame(height: 34)
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }
}

private struct NotchDownloadRow: View {
    let download: NotchDownloadsService.Download

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let progress = download.progress
            HStack(spacing: 10) {
                DownloadRing(fraction: progress.isIndeterminate ? nil : progress.fractionCompleted).frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: download.name).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    if let detail = progress.localizedAdditionalDescription, !detail.isEmpty {
                        Text(verbatim: detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                if progress.isCancellable { RoundButton(symbol: "xmark", name: "Cancel Download") { progress.cancel() } }
            }
            .frame(height: 34)
        }
    }
}

struct DownloadRing: View {
    /// nil while the size is not known.
    let fraction: Double?

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: 2.5)
            Circle().trim(from: 0, to: min(max(fraction ?? 0.25, 0.02), 1)).stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .padding(1.5)
    }
}
