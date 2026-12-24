import SwiftUI

struct BrewView: View {
    @ObservedObject private var service = BrewService.shared
    @State private var page: Page
    @State private var opened: Opened?
    @State private var search = ""
    @State private var showsNeeded = false
    @State private var removing: BrewList.Package?
    @State private var updating: [BrewList.Package] = []

    enum Page { case installed, updates, add, own, lists }
    private struct Opened: Identifiable { let id = UUID(); let list: BrewExtras.AppList }

    init(page: Page = .installed) { _page = State(initialValue: page) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Homebrew", detail: "See, update, install and remove what Homebrew put on this Mac.")
            if BrewService.brew == nil {
                VStack(spacing: 8) {
                    Text("Homebrew is not installed").font(.headline)
                    Text("It is a free tool that installs apps and command-line programs.").foregroundStyle(.secondary)
                    Link("Get It at brew.sh", destination: URL(string: "https://brew.sh")!) // swiftlint:disable:this force_unwrapping - fixed text
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content
            }
        }
        .padding(18)
        .frame(width: 620, height: 600)
        .task { await service.load() }
        .onChange(of: search) { _, new in if page == .add { service.look(for: new) } }
        .onChange(of: page) { _, new in 
            search = ""
            guard new == .add else { return }
            service.look(for: "")
            // After the tab has changed: the question stops everything else.
            Task { if OnlineNotice.homebrew.accept() { await service.loadPopular() } else { page = .installed } }
        }
        .sheet(item: $opened) { BrewAppListSheet(list: $0.list) }
        .confirmationDialog("Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { one in
            Button("Remove", role: .destructive) { service.remove(one) }
        } message: { _ in Text("Homebrew also removes what only this one needed.") }
        .confirmationDialog(updating.count == 1 ? "Update \(updating[0].name)?" : "Update All?", isPresented: Binding(get: { !updating.isEmpty }, set: { if !$0 { updating = [] } }), presenting: updating) { list in
            Button("Update") { if list.count == 1 { service.update(list[0]) } else { service.updateAll() } }
        } message: { _ in Text("Homebrew quits open apps to update them. Save your work first.") }
    }

    /// Asks first if it can quit an app.
    private func update(_ list: [BrewList.Package]) {
        if list.contains(where: \.isApp) { updating = list } else if list.count == 1 { service.update(list[0]) } else { service.updateAll() }
    }

    private var updates: [BrewList.Package] { service.packages.filter(\.isOutdated) }

    @ViewBuilder private var content: some View {
        Picker("Show", selection: $page) {
            Text("Installed").tag(Page.installed)
            Text(updates.isEmpty ? "Updates" : "Updates (\(updates.count))").tag(Page.updates)
            Text("Add New").tag(Page.add)
            Text("Your Own Apps").tag(Page.own)
            Text("Lists").tag(Page.lists)
        }
        .pickerStyle(.segmented).labelsHidden()
        switch page {
        case .own: BrewOwnApps()
        case .lists: BrewListsView()
        case .installed, .updates, .add: packages
        }
        BrewStatus()
        Text("Homebrew goes online when you search, check, update, install or add a list.").font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var packages: some View {
        HStack {
            TextField("Search", text: $search, prompt: Text(page == .add ? "Search Homebrew" : "Search")).textFieldStyle(.roundedBorder)
            switch page {
            case .updates:
                Button("Check Now") { service.check() }.disabled(service.job != nil)
                Button("Update All") { update(updates.filter(\.canUpdate)) }.buttonStyle(.borderedProminent).disabled(service.job != nil || !updates.contains(where: \.canUpdate))
            case .add: if service.isSearching { ProgressView().controlSize(.small) }
            default:
                Toggle("Show Dependencies", isOn: $showsNeeded).toggleStyle(.checkbox).fixedSize()
                BrewAppListMenu { opened = Opened(list: $0) }
            }
        }
        if page == .add, search.isEmpty, !service.popular.isEmpty { Text("Popular Apps").font(.headline) }
        BrewPackages(packages: shown, isBusy: service.job != nil, empty: empty, update: { update([$0]) }, install: service.install, remove: { removing = $0 }, pin: service.pin)
    }

    private var shown: [BrewList.Package] {
        if page == .add, !search.isEmpty { return service.found }
        if page == .add { return service.popular.map { one in service.packages.first { $0.id == one.id } ?? one } }
        return (page == .updates ? updates : service.packages.filter { showsNeeded || $0.isWanted || !search.isEmpty }).filter { one in
            search.isEmpty || [one.name, one.token, one.about].contains { $0.localizedStandardContains(search) }
        }
    }

    private var empty: LocalizedStringKey {
        if page == .add { return search.isEmpty ? "Type a name, such as firefox or ffmpeg" : service.isSearching ? "Searching…" : "Nothing found" }
        if service.isLoading, service.packages.isEmpty { return "Loading…" }
        return !search.isEmpty ? "Nothing found" : page == .updates ? "Everything is up to date" : "Nothing installed yet"
    }
}

/// What Homebrew does now, or why it could not.
struct BrewStatus: View {
    @ObservedObject private var service = BrewService.shared
    @State private var showsLog = false

    var body: some View {
        if service.job != nil || service.message != nil || showsLog { status }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let job = service.job {
                    ProgressView().controlSize(.small)
                    Text(verbatim: job + "…")
                } else if let message = service.message {
                    Text(verbatim: message).foregroundStyle(.orange).lineLimit(4).textSelection(.enabled)
                }
                Spacer()
                if !service.forTerminal.isEmpty { Button("Open in Terminal") { service.openInTerminal() } }
                Button(showsLog ? "Hide Details" : "Details") { showsLog.toggle() }
                if service.job != nil { Button("Stop") { service.stop() } }
            }
            if showsLog {
                ScrollView {
                    Text(verbatim: service.log.isEmpty ? "–" : String(service.log.suffix(8000))).font(.caption.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }
                .defaultScrollAnchor(.bottom)
                .frame(height: 130)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }
}

struct BrewPackages: View {
    let packages: [BrewList.Package]
    let isBusy: Bool
    let empty: LocalizedStringKey
    let update: (BrewList.Package) -> Void
    let install: (BrewList.Package) -> Void
    let remove: (BrewList.Package) -> Void
    let pin: (BrewList.Package) -> Void

    var body: some View {
        if packages.isEmpty {
            Text(empty).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(packages) { one in
                        row(one)
                        Divider().padding(.leading, 50)
                    }
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func row(_ one: BrewList.Package) -> some View {
        HStack(spacing: 10) {
            icon(one).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: one.name).lineLimit(1)
                    Text(verbatim: version(one)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if one.isPinned { Text("Kept at this version").font(.caption).foregroundStyle(.secondary) }
                    if one.isRetired { Text("No longer kept up").font(.caption).foregroundStyle(.orange) }
                }
                if !one.about.isEmpty { Text(verbatim: one.about).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(one.about) }
            }
            Spacer(minLength: 8)
            if one.installed == nil {
                Button("Install") { install(one) }.disabled(isBusy)
            } else if one.canUpdate {
                Button("Update") { update(one) }.disabled(isBusy)
            }
            Menu {
                if let page = one.homepage { Link("Open Website", destination: page) }
                if one.installed != nil { Button(one.isPinned ? "Allow Updates" : "Keep This Version") { pin(one) }.disabled(isBusy) }
                if one.installed != nil { Button("Remove…", role: .destructive) { remove(one) }.disabled(isBusy) }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
    }

    private func version(_ one: BrewList.Package) -> String {
        guard let installed = one.installed else { return one.latest }
        return one.isOutdated ? "\(installed) → \(one.latest)" : installed
    }

    @ViewBuilder private func icon(_ one: BrewList.Package) -> some View {
        if let bundle = one.bundle, one.installed != nil, FileManager.default.fileExists(atPath: "/Applications/\(bundle)") {
            Image(nsImage: NSWorkspace.shared.icon(forFile: "/Applications/\(bundle)")).resizable()
        } else {
            Image(systemName: one.isApp ? "app.dashed" : "terminal").font(.title3).foregroundStyle(.secondary)
        }
    }
}
