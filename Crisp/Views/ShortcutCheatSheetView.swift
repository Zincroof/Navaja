import AppKit
import SwiftUI

/// Compact searchable shortcut cheat sheet for the active app (KeyClu-style).
struct ShortcutCheatSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var service = ShortcutCheatSheetService.shared
    @State private var query: String = ""
    @State private var selectedPID: pid_t = 0

    private var availableApps: [NSRunningApplication] {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != selfPID && !$0.isTerminated }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private var filteredEntries: [ShortcutCheatSheetService.ShortcutEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return service.entries }
        return service.entries.filter {
            $0.title.lowercased().contains(needle) ||
            $0.menu.lowercased().contains(needle) ||
            $0.keys.lowercased().contains(needle)
        }
    }

    private var groupedMenus: [(menu: String, items: [ShortcutCheatSheetService.ShortcutEntry])] {
        let grouped = Dictionary(grouping: filteredEntries, by: \.menu)
        return grouped.keys.sorted().map { key in
            (menu: key, items: grouped[key] ?? [])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Shortcut Cheat Sheet")
                    .font(.headline)
                Spacer()
                Button("Refresh") { loadSelected() }
                    .controlSize(.small)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }

            HStack(spacing: 8) {
                Picker("App", selection: $selectedPID) {
                    if selectedPID == 0 { Text(verbatim: "").tag(pid_t(0)) }
                    ForEach(availableApps, id: \.processIdentifier) { app in
                        Text(app.localizedName ?? "App").tag(app.processIdentifier)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 180)
                .onChange(of: selectedPID) { _, _ in loadSelected() }

                TextField("Filter shortcuts…", text: $query)
                    .textFieldStyle(.roundedBorder)
            }

            if let message = service.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                if filteredEntries.isEmpty { Text("No results").foregroundStyle(.secondary) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(groupedMenus, id: \.menu) { group in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.menu)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(group.items) { entry in
                                    HStack {
                                        Text(entry.title)
                                            .font(.caption)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(verbatim: entry.keys)
                                            .font(.caption.monospaced())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.secondary.opacity(0.12))
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.trailing, 14)  // clear of the scroll bar
                }
                .frame(minHeight: 220, maxHeight: 360)
            }
        }
        .padding(16)
        .frame(width: 460)
        .onAppear {
            if selectedPID == 0, let first = availableApps.first {
                selectedPID = first.processIdentifier
            }
            loadSelected()
        }
    }

    private func loadSelected() {
        let app = availableApps.first { $0.processIdentifier == selectedPID }
        service.refresh(targetApp: app)
    }
}
