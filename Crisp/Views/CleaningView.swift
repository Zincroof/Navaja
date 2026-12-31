import SwiftUI

extension CleaningPlan.Kind {
    var title: LocalizedStringKey {
        switch self {
        case .installers: "Installers in Downloads and on the desktop"
        case .chatFiles: "Files from chat apps in Downloads"
        case .caches: "Old app caches"
        case .logs: "Old app logs"
        case .builds: "Xcode build files"
        }
    }
    var symbol: String {
        switch self {
        case .installers: "shippingbox"
        case .chatFiles: "bubble.left.and.bubble.right"
        case .caches: "archivebox"
        case .logs: "doc.text"
        case .builds: "hammer"
        }
    }
}

struct ScheduledCleaningView: View {
    @ObservedObject private var service = CleaningService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Scheduled Cleaning", detail: "Find old files on a schedule. Everything goes to the Trash, so you can put it back.")
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Text("Schedule").gridColumnAlignment(.trailing)
                    Picker("Schedule", selection: Binding(get: { service.plan.isOn ? service.plan.every : nil }, set: { new in
                        if let new { service.plan.every = new }
                        // The first time is one day, week or month from now. Look Now is for today.
                        if new != nil, !service.plan.isOn { service.plan.lastRun = Date() }
                        service.plan.isOn = new != nil
                    })) {
                        Text("Off").tag(CleaningPlan.Every?.none)
                        Text("Every Day").tag(CleaningPlan.Every?.some(.day))
                        Text("Every Week").tag(CleaningPlan.Every?.some(.week))
                        Text("Every Month").tag(CleaningPlan.Every?.some(.month))
                    }
                    .labelsHidden().fixedSize()
                }
                GridRow {
                    Text("Older than")
                    Picker("Older than", selection: $service.plan.days) {
                        ForEach(CleaningPlan.ages, id: \.self) { Text("\($0) days").tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                GridRow {
                    Text("Then")
                    Picker("Then", selection: $service.plan.asksFirst) {
                        Text("Show Me the List First").tag(true)
                        Text("Move Them to the Trash").tag(false)
                    }
                    .labelsHidden().fixedSize()
                }
                GridRow {
                    Text("Look for")
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(CleaningPlan.Kind.allCases) { kind in
                            Toggle(kind.title, isOn: Binding(get: { service.plan.kinds.contains(kind) }, set: { if $0 { service.plan.kinds.insert(kind) } else { service.plan.kinds.remove(kind) } }))
                                .toggleStyle(.checkbox)
                        }
                    }
                }
            }
            CleaningList(items: service.items, empty: service.plan.kinds.isEmpty ? "Choose what to look for" : "Click Look Now to see what would go")
            HStack {
                Button("Look Now") { Task { await service.find(service.plan.kinds, days: service.plan.days) } }.disabled(service.isBusy || service.plan.kinds.isEmpty)
                if let next = service.plan.next(now: Date()) {
                    Text("Next on \(next.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                CleaningTrashButton(items: service.items)
            }
        }
        .padding(18)
        .frame(width: 600, height: 620)
        // What is listed must be what was asked for.
        .onChange(of: service.plan.kinds) { service.clear() }
        .onChange(of: service.plan.days) { service.clear() }
        .onDisappear { service.clear() }
    }
}

/// Files that chat apps saved in Downloads.
struct ChatFilesView: View {
    @ObservedObject private var service = CleaningService.shared
    @State private var days = 0
    @State private var app: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Chat App Files", detail: "Files in Downloads that came from WhatsApp, Telegram, Slack and other chat apps. Your chats are not touched.")
            HStack {
                Picker("App", selection: $app) {
                    Text("All Apps").tag(String?.none)
                    ForEach(Set(files.compactMap(\.app)).sorted(), id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                }
                Picker("Older than", selection: $days) {
                    Text("Any age").tag(0)
                    ForEach(CleaningPlan.ages, id: \.self) { Text("Over \($0) days").tag($0) }
                }
                .labelsHidden()
                Spacer()
            }
            .fixedSize()
            CleaningList(items: shown, empty: service.isBusy ? "Looking…" : "No files from chat apps")
            HStack {
                Spacer()
                CleaningTrashButton(items: shown)
            }
        }
        .padding(18)
        .frame(width: 600, height: 520)
        .task(id: days) { await service.find([.chatFiles], days: days) }
        .onDisappear { service.clear() }
    }

    private var files: [CleaningService.Item] { service.items.filter { $0.kind == .chatFiles } }
    private var shown: [CleaningService.Item] { files.filter { app == nil || $0.app == app } }
}

private struct CleaningTrashButton: View {
    let items: [CleaningService.Item]
    @ObservedObject private var service = CleaningService.shared
    @State private var asks = false

    var body: some View {
        HStack {
            if service.isBusy { ProgressView().controlSize(.small) }
            if let message = service.message { Text(verbatim: message).font(.caption).foregroundStyle(.secondary) }
            Button(items.isEmpty ? "Move All to Trash" : "Move All to Trash (\(items.reduce(0) { $0 + $1.bytes }.formatted(.byteCount(style: .file, spellsOutZero: false))))") { asks = true }
                .disabled(items.isEmpty || service.isBusy)
        }
        .confirmationDialog("Move \(items.count) items to the Trash?", isPresented: $asks) {
            Button("Move to Trash", role: .destructive) { Task { await service.moveToTrash(items) } }
        }
    }
}

private struct CleaningList: View {
    let items: [CleaningService.Item]
    let empty: LocalizedStringKey

    var body: some View {
        if items.isEmpty {
            Text(empty).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        row(item)
                        Divider().padding(.leading, 44)
                    }
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func row(_ item: CleaningService.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.kind.symbol).foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(verbatim: [item.app, item.date.formatted(date: .abbreviated, time: .omitted)].compactMap { $0 }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(verbatim: item.bytes.formatted(.byteCount(style: .file, spellsOutZero: false))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.borderless).help("Show in Finder").accessibilityLabel("Show in Finder")
            Button { Task { await CleaningService.shared.moveToTrash([item]) } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Move to Trash").accessibilityLabel("Move to Trash")
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }
}
