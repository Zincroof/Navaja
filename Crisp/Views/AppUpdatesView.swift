import SwiftUI

struct AppUpdatesView: View {
    @ObservedObject private var service = AppUpdatesService.shared
    @ObservedObject private var brew = BrewService.shared
    @State private var showsAll = false
    @State private var updating: AppUpdatesService.Row?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "App Updates", detail: "Find newer versions of your apps, wherever you got them.")
            HStack {
                Button("Check for Updates") { service.check() }.buttonStyle(.borderedProminent).disabled(service.isChecking || brew.job != nil)
                if service.isChecking { ProgressView().controlSize(.small) }
                if let date = service.lastCheck, !service.isChecking {
                    Text("\(service.updates.count) of \(service.rows.count) apps have an update. Checked at \(date, format: .dateTime.hour().minute()).").foregroundStyle(.secondary)
                }
                Spacer()
                if service.lastCheck != nil { Toggle("Show All Apps", isOn: $showsAll).toggleStyle(.checkbox).fixedSize() }
            }
            if let message = service.message { Text(verbatim: message).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            let rows = showsAll ? service.rows : service.updates
            if rows.isEmpty {
                Text(service.isChecking ? "Checking…" : service.lastCheck == nil ? "Not checked yet" : "Your apps are up to date").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                AppUpdatesList(rows: rows, ignored: service.ignoredApps, isBusy: brew.job != nil, update: { updating = $0 }, openStore: service.openStore,
                               ignore: { id, isOn in service.ignoredApps = service.ignoredApps.filter { $0 != id } + (isOn ? [id] : []) })
            }
            BrewStatus()
            Text("Goes online only when you check. Homebrew's public app list covers most apps. Apple is asked about App Store apps, and the maker about some others.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 620, height: 600)
        .task { await service.compare() }
        .onChange(of: brew.job) { _, job in if job == nil { Task { await service.compare() } } }
        .confirmationDialog("Update \(updating?.app.name ?? "")?", isPresented: Binding(get: { updating != nil }, set: { if !$0 { updating = nil } }), presenting: updating) { row in
            Button("Update") {
                if let token = AppUpdatesService.homebrewToken(row) { brew.update(BrewList.Package(token: token, isApp: true, name: row.app.name)) }
            }
        } message: { _ in Text("Homebrew quits the app to update it. Save your work first.") }
    }
}

struct AppUpdatesList: View {
    let rows: [AppUpdatesService.Row]
    let ignored: [String]
    let isBusy: Bool
    let update: (AppUpdatesService.Row) -> Void
    let openStore: (AppUpdatesService.Row) -> Void
    let ignore: (String, Bool) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    line(row)
                    Divider().padding(.leading, 50)
                }
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func line(_ row: AppUpdatesService.Row) -> some View {
        let isIgnored = ignored.contains(row.app.bundleID)
        return HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: row.app.path)).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: row.app.name).lineLimit(1)
                Text(verbatim: versions(row)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if isIgnored {
                Text("Ignored").foregroundStyle(.secondary)
            } else if row.isOutdated == true {
                button(row)
            } else {
                Text(row.isOutdated == nil ? "Not in any list" : "Up to date").foregroundStyle(.secondary)
            }
            Menu {
                if let url = row.latest?.download { Link("Download in Browser", destination: url) }
                if let url = row.latest?.website { Link("Open Website", destination: url) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: row.app.path)]) }
                Divider()
                Button(isIgnored ? "Stop Ignoring" : "Ignore Updates") { ignore(row.app.bundleID, !isIgnored) }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
    }

    private func versions(_ row: AppUpdatesService.Row) -> String {
        guard row.isOutdated == true, let latest = row.latest?.version else { return row.app.shown }
        let change = AppUpdates.change(from: row.app, to: latest)
        return change.from.map { "\($0) → \(change.to)" } ?? String(localized: "\(change.to) is available")
    }

    @ViewBuilder private func button(_ row: AppUpdatesService.Row) -> some View {
        if row.latest?.source == .store {
            Button("App Store") { openStore(row) }
        } else if AppUpdatesService.homebrewToken(row) != nil {
            Button("Update") { update(row) }.disabled(isBusy)
        } else if row.latest?.updatesItself == true {
            Button("Open App") { NSWorkspace.shared.open(URL(fileURLWithPath: row.app.path)) }.help("This app updates itself once it is open")
        } else if let url = row.latest?.download {
            Button("Download") { NSWorkspace.shared.open(url) }.help("Opens the maker's download in your browser")
        }
    }
}
