import SwiftUI

struct ProcessView: View {
    @ObservedObject private var service = ProcessService.shared
    @State private var page = Page.processor
    @State private var search = ""
    @State private var stopping: ProcessStop?

    enum Page { case processor, memory, ports }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Processes & Ports", detail: "See what's slowing your Mac down or using a port, and stop it.")
            Picker("Show", selection: $page) {
                Text("Processor").tag(Page.processor)
                Text("Memory").tag(Page.memory)
                Text("Ports").tag(Page.ports)
            }
            .pickerStyle(.segmented).labelsHidden()
            TextField("Search", text: $search, prompt: Text(page == .ports ? "Port or name, such as 3000" : "Name")).textFieldStyle(.roundedBorder)
            if page == .ports {
                ListenerRows(listeners: ports, isFiltered: !search.isEmpty, stop: { stopping = $0 })
            } else {
                ProcessRows(items: items, isFiltered: !search.isEmpty, showsMemory: page == .memory, stop: { stopping = $0 }, quit: { service.stop($0.pids, path: $0.path, name: $0.name, isForced: false) })
            }
            if let message = service.message { Text(verbatim: message).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            Text(page == .ports ? "Shows your own programs. macOS hides the ones of other users." : page == .processor ? "100% is one core fully busy, as in Activity Monitor." : "An app and all its helpers count together.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 600, height: 600)
        .task(id: page == .ports) {
            while !Task.isCancelled {
                if page == .ports { await service.lookAtPorts() } else { await service.look() }
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .confirmationDialog(stopping.map { $0.isForced ? "Force \($0.name) to quit?" : "Stop \($0.name)?" } ?? "", isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }), presenting: stopping) { one in
            Button(one.isForced ? "Force Quit" : "Stop", role: .destructive) { service.stop(one.pids, path: one.path, name: one.name, isForced: one.isForced) }
        } message: { one in
            Text(one.isForced ? "You lose anything you haven't saved in it." : "It ends right away and may lose what it is working on.")
        }
    }

    private var items: [ProcessList.Item] {
        let found = service.items.filter { search.isEmpty || $0.name.localizedStandardContains(search) }
        return Array(found.sorted { page == .memory ? $0.memory > $1.memory : ($0.cpu, $0.memory) > ($1.cpu, $1.memory) }.prefix(search.isEmpty ? 40 : 200))
    }

    private var ports: [ProcessService.Listener] {
        let text = search.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        return service.listeners.filter { one in text.isEmpty || String(one.port.number).hasPrefix(text) || [one.name, one.port.command, one.folder ?? ""].contains { $0.localizedStandardContains(text) } }
    }
}

struct ProcessStop {
    let name: String
    let path: String
    let pids: [Int32]
    let isForced: Bool
}

private struct ProcessIcon: View {
    let path: String

    var body: some View {
        Group {
            if path.hasSuffix(".app") { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable() } else {
                Image(systemName: ProcessList.isPartOfMacOS(path) ? "gearshape" : "terminal").font(.title3).foregroundStyle(.secondary)
            }
        }
        .frame(width: 26, height: 26)
    }
}

/// Why there is no button.
private struct ProtectedLabel: View {
    let path: String
    let isOwn: Bool

    var body: some View {
        if ProcessList.isPartOfMacOS(path) { Text("macOS").foregroundStyle(.tertiary) } else if !isOwn {
            Text("Admin").foregroundStyle(.tertiary).help("Runs as an administrator or another user, so Navaja can't stop it")
        } else {
            // Keeps the numbers in line.
            Color.clear.frame(height: 1)
        }
    }
}

struct ProcessRows: View {
    let items: [ProcessList.Item]
    let isFiltered: Bool
    let showsMemory: Bool
    let stop: (ProcessStop) -> Void
    let quit: (ProcessList.Item) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    HStack(spacing: 10) {
                        ProcessIcon(path: item.path)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: item.name).lineLimit(1).truncationMode(.middle)
                            if let meaning = ProcessList.meaning(item.path) { Text(verbatim: meaning).font(.caption).foregroundStyle(.secondary).lineLimit(1) } else if item.pids.count > 1 {
                                Text("\(item.pids.count) processes").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        Text(verbatim: showsMemory ? Int64(item.memory).formatted(.byteCount(style: .memory, spellsOutZero: false)) : (item.cpu / 100).formatted(.percent.precision(.fractionLength(item.cpu < 10 ? 1 : 0))))
                            .monospacedDigit().foregroundStyle(.secondary)
                        Group {
                            if item.isProtected { ProtectedLabel(path: item.path, isOwn: item.pids.contains(getpid())) } else if item.isApp { Button("Quit") { quit(item) } } else {
                                Button("Stop") { stop(ProcessStop(name: item.name, path: item.path, pids: item.pids, isForced: false)) }
                            }
                        }
                        .frame(width: 60, alignment: .trailing)
                        Menu {
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) }
                            Button("Copy Process ID") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(String(item.pids[0]), forType: .string)
                            }
                            if !item.isProtected {
                                Divider()
                                Button("Force Quit…", role: .destructive) { stop(ProcessStop(name: item.name, path: item.path, pids: item.pids, isForced: true)) }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    Divider().padding(.leading, 48)
                }
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { if items.isEmpty { Text(isFiltered ? "No results" : "Loading…").foregroundStyle(.secondary) } }
    }
}

struct ListenerRows: View {
    let listeners: [ProcessService.Listener]
    let isFiltered: Bool
    let stop: (ProcessStop) -> Void

    var body: some View {
        if listeners.isEmpty {
            Text(!isFiltered ? "No ports in use" : "No results").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(listeners) { one in
                        HStack(spacing: 10) {
                            ProcessIcon(path: ProcessList.app(of: one.path) ?? one.path)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: one.name).lineLimit(1)
                                if let meaning = ProcessList.meaning(one.path) { Text(verbatim: meaning).font(.caption).foregroundStyle(.secondary).lineLimit(1) } else if let folder = one.folder { Text(verbatim: folder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head) }
                            }
                            Spacer(minLength: 8)
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(verbatim: String(one.port.number)).monospacedDigit()
                                Text(one.port.isOpen ? "Open to your network" : "Only this Mac").font(.caption).foregroundStyle(.secondary)
                            }
                            Group {
                                if one.isProtected { ProtectedLabel(path: one.path, isOwn: one.port.pid == getpid()) } else { Button("Stop") { stop(request(one, isForced: false)) } }
                            }
                            .frame(width: 60, alignment: .trailing)
                            Menu {
                                if let url = URL(string: "http://localhost:\(one.port.number)") { Link("Open in Browser", destination: url) }
                                Button("Copy Process ID") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(String(one.port.pid), forType: .string)
                                }
                                if !one.isProtected {
                                    Divider()
                                    Button("Force Quit…", role: .destructive) { stop(request(one, isForced: true)) }
                                }
                            } label: { Image(systemName: "ellipsis.circle") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        Divider().padding(.leading, 48)
                    }
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func request(_ one: ProcessService.Listener, isForced: Bool) -> ProcessStop {
        ProcessStop(name: one.name, path: one.path, pids: [one.port.pid], isForced: isForced)
    }
}
