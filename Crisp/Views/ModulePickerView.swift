import AppKit
import SwiftUI

/// In-app Suite & Module Picker backed by `FeatureCatalog` and `ModuleStore`.
struct ModulePickerView: View {
    @ObservedObject private var store = ModuleStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var copiedLink = false

    private static let groupOrder: [(id: String, title: String)] = [
        ("displays", "Displays"),
        ("audio", "Audio & Mic"),
        ("power", "Power & Focus"),
        ("windows", "Windows & Input"),
        ("privacy", "Privacy & Security"),
        ("maintenance", "Rescue & Cleanup"),
        ("pro", "Coming Later"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Choose Your Tools")
                        .font(.title3.weight(.semibold))
                    Text("Pick a set or choose tools one by one. Tools that are off don't run.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(store.enabledIDs.count) on")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: Capsule())
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    suitesSection
                    ForEach(Self.groupOrder, id: \.id) { group in
                        let items = FeatureCatalog.features.filter { $0.group == group.id }
                        if !items.isEmpty {
                            groupSection(title: group.title, items: items)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Divider()

            HStack(spacing: 10) {
                Button("Reset Defaults") {
                    store.resetToDefaults()
                    copiedLink = false
                }
                Button(copiedLink ? "Copied Link" : "Copy Setup Link") {
                    copyConfigureLink()
                }
                .disabled(store.enabledIDs.isEmpty)
                Spacer()
                if let summary = store.lastConfigureSummary {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 640, height: 540)
    }

    private var suitesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Starter Sets")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 8) {
                ForEach(FeatureCatalog.suites) { suite in
                    let isActive = store.activeSuiteID == suite.id
                    Button {
                        store.applySuite(suite.id)
                        copiedLink = false
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(suite.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                        .font(.caption)
                                }
                            }
                            Text(suite.tagline)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2, reservesSpace: true)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isActive ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(isActive ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func groupSection(title: String, items: [FeatureCatalog.Feature]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items) { item in
                    Toggle(isOn: Binding(
                        get: { store.isEnabled(item.id) },
                        set: {
                            store.setEnabled($0, for: item.id)
                            copiedLink = false
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.name)
                                    .font(.subheadline.weight(.medium))
                                if let permission = item.permission {
                                    badge(permission, tint: .orange)
                                }
                                if !item.shipped {
                                    badge("Soon", tint: .secondary)
                                }
                                if item.tier == .addon {
                                    badge("$\(item.priceUSD)", tint: .blue)
                                }
                            }
                            Text(item.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private func badge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(tint.opacity(0.12), in: Capsule())
    }

    private func copyConfigureLink() {
        guard let url = FeatureCatalog.makeConfigureURL(
            enable: store.enabledIDs,
            suiteID: store.activeSuiteID
        ) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(url.absoluteString, forType: .string)
        copiedLink = true
    }
}
