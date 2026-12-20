import SwiftUI

/// Compact on-demand sheet for Mole-style App Uninstaller & Safe Cache Cleaner.
/// Nothing runs until the user explicitly presses Scan.
struct MoleToolsView: View {
    @ObservedObject private var uninstaller = AppUninstallerService.shared
    @ObservedObject private var cleaner = DiskCleanerService.shared
    @State private var selectedTab: ToolTab = .uninstaller
    @State private var pendingUninstall: AppUninstallerService.InstalledApp?
    @Environment(\.dismiss) private var dismiss

    enum ToolTab: String, CaseIterable, Identifiable {
        case uninstaller = "Apps"
        case cleaner = "Clean"

        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Picker("", selection: $selectedTab) {
                    ForEach(ToolTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            if selectedTab == .uninstaller {
                uninstallerContent
            } else {
                cleanerContent
            }
        }
        .padding(16)
        .frame(width: 560, height: 420)
        .confirmationDialog(
            pendingUninstall.map { "Move \($0.name) and \($0.remnants.count) leftover items to Trash?" } ?? "Move to Trash?",
            isPresented: Binding(
                get: { pendingUninstall != nil },
                set: { if !$0 { pendingUninstall = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let app = pendingUninstall {
                Button("Move to Trash", role: .destructive) {
                    uninstaller.moveToTrash(app)
                    pendingUninstall = nil
                }
            }
            Button("Cancel", role: .cancel) { pendingUninstall = nil }
        }
    }

    private var uninstallerContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(uninstaller.isScanning ? "Scanning…" : "Scan Apps") {
                    uninstaller.scan()
                }
                .disabled(uninstaller.isScanning)
                Picker("Sort", selection: $uninstaller.sortOrder) {
                    ForEach(AppUninstallerService.SortOrder.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .frame(width: 170)
                Spacer()
                if !uninstaller.apps.isEmpty {
                    Text("\(uninstaller.apps.count) apps")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let status = uninstaller.lastStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if uninstaller.sortedApps.isEmpty {
                Spacer()
                Text(uninstaller.isScanning ? "Scanning applications and ~/Library remnants…" : "Click Scan Apps to inspect size, install date, last used, and leftover files.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                List(uninstaller.sortedApps) { app in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                            .resizable()
                            .frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: app.name)
                                .font(.body.weight(.medium))
                            Text(metadataLine(for: app))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(AppUninstallerService.formatBytes(app.totalSize))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button("Trash") {
                            pendingUninstall = app
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }
        }
    }

    private var cleanerContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(cleaner.isScanning ? "Scanning…" : "Scan Caches") {
                    cleaner.scan()
                }
                .disabled(cleaner.isScanning)
                Spacer()
                if cleaner.totalBytes > 0 {
                    Text("Reclaimable: \(AppUninstallerService.formatBytes(cleaner.totalBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if let status = cleaner.lastStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if cleaner.categories.isEmpty {
                Spacer()
                Text(cleaner.isScanning ? "Checking caches, logs, and dev artifacts…" : "Click Scan Caches to preview safe reclaimable space. Everything moves to Trash — nothing is permanently deleted.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                List(cleaner.categories) { category in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(category.title)
                                .font(.body.weight(.medium))
                            Text("\(category.detail) · \(category.items.count) items")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(AppUninstallerService.formatBytes(category.bytes))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button("Move to Trash") {
                            cleaner.clean(category)
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }
        }
    }

    private func metadataLine(for app: AppUninstallerService.InstalledApp) -> String {
        var parts: [String] = []
        if let version = app.version { parts.append("v\(version)") }
        if let installed = app.dateInstalled {
            parts.append("Installed \(installed.formatted(date: .abbreviated, time: .omitted))")
        }
        if let lastUsed = app.lastUsed {
            parts.append("Used \(lastUsed.formatted(date: .abbreviated, time: .omitted))")
        }
        if !app.remnants.isEmpty {
            parts.append("\(app.remnants.count) leftovers (\(AppUninstallerService.formatBytes(app.remnantsSize)))")
        }
        return parts.joined(separator: " · ")
    }
}
