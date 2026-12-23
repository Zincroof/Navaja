import SwiftUI

struct HostsFileView: View {
    @ObservedObject private var service = HostsFileService.shared
    @State private var name = ""
    @State private var address = ""
    @State private var blocks = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Hosts File", detail: "Block websites, or send a name to another address, for every app on this Mac.")
            HStack(spacing: 8) {
                Picker("Action", selection: $blocks) {
                    Text("Block").tag(true)
                    Text("Send").tag(false)
                }
                .labelsHidden().fixedSize()
                TextField("Website", text: $name, prompt: Text(verbatim: "example.com")).textFieldStyle(.roundedBorder).labelsHidden().onSubmit(add)
                if !blocks {
                    Text("to")
                    TextField("Address", text: $address, prompt: Text(verbatim: "192.168.1.10")).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 150).onSubmit(add)
                }
                Button("Add", action: add).disabled(!canAdd)
            }
            HostsFileList(rows: service.file.rows, set: { service.file.set($0, isOn: $1) }, remove: { service.file.remove($0) })
            if let message = service.message { Text(verbatim: message).font(.callout).foregroundStyle(.orange) }
            HStack {
                if service.canPutBack { Button("Put Back Original") { service.putBack() }.help("The file as it was before Navaja first changed it") }
                Spacer()
                if service.isSaving { ProgressView().controlSize(.small) }
                if service.isChanged { Text("macOS asks for your password.").font(.caption).foregroundStyle(.secondary) }
                Button("Undo Changes") { service.load() }.disabled(!service.isChanged || service.isSaving)
                Button("Save") { service.save() }.buttonStyle(.borderedProminent).disabled(!service.isChanged || service.isSaving)
            }
        }
        .padding(18)
        .frame(width: 580, height: 480)
        .onAppear { if !service.isChanged { service.load() } }
    }

    private var canAdd: Bool { HostsFile.name(from: name) != nil && (blocks || HostsFile.isAddress(address)) }

    private func add() {
        guard canAdd, let new = HostsFile.name(from: name) else { return }
        if blocks { service.file.block(new) } else { service.file.point(new, to: address) }
        name = ""
        address = ""
    }
}

struct HostsFileList: View {
    let rows: [HostsFile.Row]
    let set: (HostsFile.Row, Bool) -> Void
    let remove: (HostsFile.Row) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        Toggle("On", isOn: Binding(get: { row.entry.isOn }, set: { set(row, $0) })).labelsHidden().toggleStyle(.checkbox).disabled(row.isSystem)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: row.entry.names.joined(separator: ", ")).lineLimit(1).truncationMode(.middle)
                            if !row.entry.note.isEmpty { Text(verbatim: row.entry.note).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        Spacer(minLength: 12)
                        if row.isBlocked { Text("Blocked").foregroundStyle(.secondary) } else { Text(verbatim: row.entry.address).monospacedDigit().foregroundStyle(.secondary) }
                        if row.isSystem {
                            Image(systemName: "lock").foregroundStyle(.secondary).frame(width: 18).help("macOS needs this one")
                        } else {
                            Button { remove(row) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless).frame(width: 18)
                                .accessibilityLabel("Remove")
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .opacity(row.entry.isOn ? 1 : 0.6)
                    Divider().padding(.leading, 12)
                }
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
