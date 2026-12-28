import SwiftUI

/// Settings > Permissions: what each permission is for, which tools use it, and which ones
/// nothing needs any more.
struct PermissionsView: View {
    @ObservedObject private var service = PermissionsService.shared

    var body: some View {
        let summary = PermissionsSummary.classify(service.entries)
        Form {
            Section {
                Text("Navaja asks for a permission only when you turn on a tool that needs it. Turn those tools off later and you can take the permission back in System Settings.")
                    .foregroundStyle(.secondary)
                Button("Refresh") { service.refresh() }
            }
            if !summary.missingForActiveTools.isEmpty {
                group("Needed by Tools That Are On", summary.missingForActiveTools, tint: .orange, symbol: "exclamationmark.triangle.fill", button: "Open System Settings", note: nil)
            }
            if !summary.grantedButUnused.isEmpty {
                group("Allowed, but Not Used", summary.grantedButUnused, tint: .blue, symbol: "minus.circle.fill", button: "Take Back in System Settings",
                      note: "No tool that is on needs this now. You can turn it off in System Settings.")
            }
            if !summary.activeAndGranted.isEmpty {
                group("In Use", summary.activeAndGranted, tint: .green, symbol: "checkmark.circle.fill", button: "Open System Settings", note: nil)
            }
            if !summary.notNeeded.isEmpty {
                group("Not Needed Right Now", summary.notNeeded, tint: .secondary, symbol: "circle", button: "Open System Settings", note: nil)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
        .onAppear { service.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in service.refresh() }
    }

    private func group(_ title: LocalizedStringKey, _ entries: [PermissionEntry], tint: Color, symbol: String, button: LocalizedStringKey, note: LocalizedStringKey?) -> some View {
        Section {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label {
                            Text(verbatim: String(localized: String.LocalizationValue(entry.kind.title))).fontWeight(.medium)
                        } icon: {
                            if entry.state == .systemManaged {
                                Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
                            } else {
                                Image(systemName: symbol).foregroundStyle(tint)
                            }
                        }
                        Spacer()
                        Button(button) { service.openSettings(for: entry.kind) }
                    }
                    Text(verbatim: String(localized: String.LocalizationValue(entry.kind.whyNeeded))).font(.caption).foregroundStyle(.secondary)
                    if entry.state == .systemManaged {
                        Text("macOS does not say if this is allowed until a tool asks.").font(.caption).foregroundStyle(.secondary)
                    }
                    if !entry.tools.isEmpty {
                        Text(verbatim: Self.toolLine(entry)).font(.caption).foregroundStyle(.secondary)
                    }
                    if let note { Text(note).font(.caption).foregroundStyle(tint) }
                }
            }
        } header: {
            Text(title)
        }
    }

    private static func toolLine(_ entry: PermissionEntry) -> String {
        let shown = entry.hasActiveTool ? entry.activeTools : entry.tools
        let names = shown.map(\.name).sorted().joined(separator: ", ")
        return entry.hasActiveTool ? String(localized: "Used by: \(names)") : String(localized: "Would be used by: \(names)")
    }
}
