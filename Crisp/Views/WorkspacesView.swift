import SwiftUI

struct WorkspacesView: View {
    @ObservedObject private var service = WorkspaceService.shared
    @State private var deleting: Workspace?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "Workspaces", detail: "Save your open apps and where their windows are. Bring them back with one click.")
            if service.workspaces.isEmpty {
                VStack(spacing: 6) {
                    Text("No workspaces yet").font(.headline)
                    Text("Arrange your windows the way you like, then save them.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 10) { ForEach(service.workspaces) { card($0) } }
                }
            }
            if let message = service.message { Text(verbatim: message).font(.callout).foregroundStyle(.orange) }
            HStack {
                Text("Saves the windows you can see now, not what is in them.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Save Current Windows") { service.add() }.buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 520, height: 500)
        .confirmationDialog("Delete this workspace?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { one in
            Button("Delete \(one.name)", role: .destructive) { service.delete(one.id) }
        } message: { _ in Text("Your apps and windows stay as they are.") }
    }

    private func card(_ one: Workspace) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("Name", text: Binding(get: { one.name }, set: { service.rename(one.id, to: $0) }))
                    .textFieldStyle(.plain).font(.headline)
                if service.opening == one.id { ProgressView().controlSize(.small) }
                Button("Open") { service.open(one.id) }.disabled(service.opening != nil)
                Menu {
                    Button("Update to Current Windows") { service.update(one.id) }
                    Button("Delete…", role: .destructive) { deleting = one }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            }
            HStack(spacing: 6) {
                ForEach(one.apps.prefix(12), id: \.bundleID) { app in
                    Image(nsImage: Self.icon(app.bundleID)).resizable().frame(width: 26, height: 26)
                        .help(app.windows.count == 1 ? "\(app.name), 1 window" : "\(app.name), \(app.windows.count) windows")
                        .accessibilityLabel(Text(verbatim: app.name))
                }
                if one.apps.count > 12 { Text("+\(one.apps.count - 12)").foregroundStyle(.secondary) }
            }
            Toggle("Hide Other Apps", isOn: Binding(get: { one.hidesOthers }, set: { service.setHidesOthers($0, one.id) })).toggleStyle(.checkbox)
            ShortcutRecorderRow(label: "Shortcut", shortcut: Binding(get: { one.shortcut }, set: { service.setShortcut($0, one.id) }), stopsOnPanelClose: false)
                .padding(.horizontal, -12)  // the row's own inset is for the panel
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private static func icon(_ bundleID: String) -> NSImage {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil) ?? NSImage()
    }
}

/// Settings > Windows: opens the window, and each workspace.
struct WorkspacesRow: View {
    @ObservedObject private var service = WorkspaceService.shared

    var body: some View {
        CenteredRow(title: "Workspaces", detail: Text("Bring back a set of apps and windows with one click")) {
            Button("Edit…") { ToolWindow.shared.open("workspaces") }
        }
        ForEach(service.workspaces) { one in
            LabeledContent {
                HStack(spacing: 8) {
                    if service.opening == one.id { ProgressView().controlSize(.small) }
                    Button("Open") { service.open(one.id) }.disabled(service.opening != nil)
                }
            } label: { Text(verbatim: one.name) }
            .padding(.leading, 16)
        }
    }
}
