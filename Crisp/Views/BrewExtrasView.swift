import SwiftUI
import UniformTypeIdentifiers

/// Apps you installed yourself, which Homebrew can update from now on.
struct BrewOwnApps: View {
    @ObservedObject private var service = BrewService.shared
    @State private var asking: [BrewExtras.Own] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Homebrew can update apps you installed yourself. It downloads each one again to compare it, and your app and its settings stay as they are.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Button("Take Over All") { asking = ready }.disabled(service.job != nil || ready.isEmpty)
            }
            if let own = service.own, !own.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(own) { one in
                            row(one)
                            Divider().padding(.leading, 50)
                        }
                    }
                }
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text(service.own == nil ? "Looking at your apps…" : "Homebrew has no other apps of yours in its list").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await service.findOwn() }
        .confirmationDialog(asking.count == 1 ? "Let Homebrew update \(asking[0].app.name)?" : "Let Homebrew update \(asking.count) apps?",
                            isPresented: Binding(get: { !asking.isEmpty }, set: { if !$0 { asking = [] } }), presenting: asking) { list in
            Button("Take Over") { service.takeOver(list) }
        } message: { _ in Text("If you remove one with Homebrew later, the app goes too.") }
    }

    private var ready: [BrewExtras.Own] { (service.own ?? []).filter(\.isReady) }

    private func row(_ one: BrewExtras.Own) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: one.app.path)).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: one.app.name).lineLimit(1)
                    Text(verbatim: one.app.shown).font(.caption).foregroundStyle(.secondary)
                }
                if one.isReady {
                    Text(verbatim: one.token).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Homebrew has \(one.latest). Update the app first.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button("Take Over") { asking = [one] }.disabled(service.job != nil || !one.isReady)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
    }
}

/// Lists of apps that other people keep.
struct BrewListsView: View {
    @ObservedObject private var service = BrewService.shared
    @State private var name = ""
    @State private var trusting: BrewExtras.List?
    @State private var removing: BrewExtras.List?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Some developers keep their own list of apps, which Homebrew calls a tap. Homebrew does not check what is in them.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("List", text: $name, prompt: Text("owner/name or a GitHub address")).textFieldStyle(.roundedBorder).onSubmit(add)
                Button("Add") { add() }.disabled(service.job != nil || BrewExtras.listName(name) == nil)
            }
            if service.lists.isEmpty {
                Text("No other lists").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(service.lists) { list in
                            row(list)
                            Divider().padding(.leading, 12)
                        }
                    }
                }
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .confirmationDialog("Trust \(trusting?.name ?? "")?", isPresented: Binding(get: { trusting != nil }, set: { if !$0 { trusting = nil } }), presenting: trusting) { list in
            Button("Trust") { service.trust(list) }
        } message: { _ in Text("What you install from it can do anything you can do on this Mac. Only trust people you know.") }
        .confirmationDialog("Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { list in
            Button("Remove", role: .destructive) { service.removeList(list) }
        } message: { _ in Text("You can only remove a list when nothing from it is installed.") }
    }

    private func add() {
        guard service.job == nil, let list = BrewExtras.listName(name) else { return }
        service.addList(list)
        name = ""
    }

    private func row(_ list: BrewExtras.List) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: list.name).lineLimit(1)
                HStack(spacing: 6) {
                    Text(list.count == 1 ? "1 package" : "\(list.count) packages")
                    if !list.isTrusted { Text("Not trusted, so nothing in it runs").foregroundStyle(.orange) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if !list.isTrusted { Button("Trust…") { trusting = list }.disabled(service.job != nil) }
            Menu {
                if let page = list.website { Link("Open Website", destination: page) }
                if list.isTrusted { Button("Stop Trusting") { service.trust(list) }.disabled(service.job != nil) }
                Button("Remove…", role: .destructive) { removing = list }.disabled(service.job != nil)
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
    }
}

/// Saves the names of what is installed, and installs them on another Mac.
struct BrewAppListMenu: View {
    @ObservedObject private var service = BrewService.shared
    let open: (BrewExtras.AppList) -> Void
    @State private var problem: String?

    var body: some View {
        Menu("App List") {
            Button("Save App List…") { save() }.disabled(service.packages.isEmpty)
            Button("Open App List…") { choose() }.disabled(service.job != nil)
        }
        .fixedSize()
        .help("Save the names of your Homebrew apps in a file, and install them all on another Mac.")
        .alert("App List", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }), presenting: problem) { _ in } message: { Text(verbatim: $0) }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Brewfile"
        panel.message = String(localized: "The file has only the names of your Homebrew apps and tools.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try BrewExtras.file(service.packages, lists: service.lists.map(\.name)).write(to: url, atomically: true, encoding: .utf8)
        } catch { problem = error.localizedDescription }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.data]
        panel.message = String(localized: "Choose an app list saved with Navaja, or another Brewfile.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 1_000_000, let text = try? String(contentsOf: url, encoding: .utf8),
              case let list = BrewExtras.read(text), !list.isEmpty else {
            problem = String(localized: "There are no Homebrew apps in this file.")
            return
        }
        open(list)
    }
}

/// What a saved list has that this Mac does not.
struct BrewAppListSheet: View {
    let list: BrewExtras.AppList
    @ObservedObject private var service = BrewService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var missing: [BrewList.Package]?
    @State private var chosen: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Install from App List").font(.headline)
            if let missing {
                if missing.isEmpty {
                    Text("Everything on this list is already installed.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(missing) { one in
                                row(one)
                                Divider().padding(.leading, 12)
                            }
                        }
                    }
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if list.skipped > 0 { Text(list.skipped == 1 ? "1 line is not for Homebrew and was skipped." : "\(list.skipped) lines are not for Homebrew and were skipped.").font(.caption).foregroundStyle(.secondary) }
            HStack {
                Text("\(chosen.count) selected").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Install") {
                    let picked = (missing ?? []).filter { chosen.contains($0.id) }
                    dismiss()
                    service.installAll(picked)
                }
                .buttonStyle(.borderedProminent).disabled(chosen.isEmpty || service.job != nil)
            }
        }
        .padding(18)
        .frame(width: 480, height: 460)
        .task {
            let found = await service.missing(list)
            missing = found
            chosen = Set(found.filter { canInstall($0) && isKnown($0) }.map(\.id))
        }
    }

    /// From someone else's list only once the user added and trusted it.
    private func canInstall(_ one: BrewList.Package) -> Bool {
        BrewExtras.list(of: one.token).map { name in service.lists.contains { $0.name == name && $0.isTrusted } } ?? true
    }

    /// A name Homebrew does not have may be a typing mistake, or a name someone made up to catch one.
    private func isKnown(_ one: BrewList.Package) -> Bool { !one.latest.isEmpty || BrewExtras.list(of: one.token) != nil }

    private func row(_ one: BrewList.Package) -> some View {
        Toggle(isOn: Binding(get: { chosen.contains(one.id) }, set: { if $0 { chosen.insert(one.id) } else { chosen.remove(one.id) } })) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: one.name).lineLimit(1)
                if !isKnown(one) {
                    Text("Homebrew does not know this name").font(.caption).foregroundStyle(.orange)
                } else if canInstall(one) {
                    if !one.about.isEmpty { Text(verbatim: one.about).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                } else {
                    Text("Add and trust \(BrewExtras.list(of: one.token) ?? "") in Lists first").font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .toggleStyle(.checkbox).disabled(!canInstall(one))
        .padding(.horizontal, 12).padding(.vertical, 6)
    }
}
