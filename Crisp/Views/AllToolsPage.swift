import AppKit
import SwiftUI

/// Settings > All Tools: everything Navaja can do, by page, with a switch for each extra.
struct AllToolsPage: View {
    let show: (String) -> Void
    @ObservedObject private var store = ModuleStore.shared
    @State private var copiedLink = false

    var body: some View {
        let ready = FeatureCatalog.features.filter { $0.shipped && ToolRow.isAvailable($0.id) }
        let on = ready.filter { ToolPlaces.alwaysShown.contains($0.id) || store.isEnabled($0.id) }
        Form {
            Section {
                CenteredRow(title: "Choose Your Tools", detail: Text("\(on.count) of \(ready.count) on. Tools that are off are not shown in Settings.")) {
                    HStack(spacing: 8) {
                        Button("Turn On All") { store.enableAll() }.disabled(on.count == ready.count)
                        Button("Reset") { store.resetToDefaults() }
                    }
                }
                CenteredRow(title: "Setup Link", detail: Text("Opens Navaja on another Mac with the same tools")) {
                    Button(copiedLink ? "Copied" : "Copy Link", action: copyLink)
                }
            }
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 8)], spacing: 8) {
                    ForEach(FeatureCatalog.suites) { SetButton(suite: $0, isActive: store.activeSuiteID == $0.id) }
                }
            } header: {
                Text("Starter Sets")
            } footer: {
                Text("A set replaces the tools that are on now.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(ToolPlaces.pages, id: \.page) { place in
                if let page = SettingsPage(rawValue: place.page) {
                    Section(page.title) {
                        ForEach(place.tools.compactMap { id in ready.first { $0.id == id } }) { row($0) }
                    }
                }
            }
            Section("Coming Later") {
                ForEach(FeatureCatalog.features.filter { !$0.shipped }) { tool in
                    CenteredRow(title: LocalizedStringKey(tool.name), detail: Text(LocalizedStringKey(tool.summary))) { EmptyView() }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
        .onChange(of: store.enabledIDs) { copiedLink = false }
    }

    private func row(_ tool: FeatureCatalog.Feature) -> some View {
        let isExtra = !ToolPlaces.alwaysShown.contains(tool.id), isOn = !isExtra || store.isEnabled(tool.id)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(tool.name))
                Text(LocalizedStringKey(tool.summary)).font(.subheadline).foregroundStyle(.secondary)
                if let permission = tool.permission {
                    Label("Needs \(permission)", systemImage: "hand.raised").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if isOn { Button("Show") { show(tool.id) } }
            if isExtra {
                Toggle(LocalizedStringKey(tool.name), isOn: Binding(get: { store.isEnabled(tool.id) }, set: { store.setEnabled($0, for: tool.id) }))
                    .labelHidden { store.setEnabled(!store.isEnabled(tool.id), for: tool.id) }
            }
        }
    }

    private func copyLink() {
        guard let url = FeatureCatalog.makeConfigureURL(enable: store.enabledIDs, suiteID: store.activeSuiteID) else { return }
        NSPasteboard.general.clearContents()
        copiedLink = NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
}

private struct SetButton: View {
    let suite: FeatureCatalog.Suite
    let isActive: Bool

    var body: some View {
        Button { ModuleStore.shared.applySuite(suite.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(LocalizedStringKey(suite.name)).fontWeight(.medium)
                    Spacer(minLength: 0)
                    if isActive { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                }
                Text(LocalizedStringKey(suite.tagline)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading).minimumScaleFactor(0.8)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isActive ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.quaternary.opacity(0.5)), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
