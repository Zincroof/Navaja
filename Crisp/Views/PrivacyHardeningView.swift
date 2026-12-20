import SwiftUI

/// Compact modal sheet for safe, reversible macOS telemetry & web-suggestion toggles,
/// plus deep links to SIP-protected System Settings panes.
struct PrivacyHardeningView: View {
    @ObservedObject private var privacy = PrivacyHardeningService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("macOS Privacy Hardening")
                        .font(.title3.weight(.semibold))
                    Text("Reversible user-space switches. Never uses sudo or breaks updates.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Form {
                Section("User-Space Preferences") {
                    ForEach(PrivacyHardeningService.items) { item in
                        Toggle(isOn: Binding(
                            get: { privacy.hardenedStates[item.id] ?? false },
                            set: { privacy.setHardened($0, for: item) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                Text(item.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(privacy.busyItemID != nil)
                    }
                }

                Section("System Settings (Protected by macOS)") {
                    ForEach(PrivacyHardeningService.settingsLinks) { link in
                        HStack {
                            Text(link.title)
                            Spacer()
                            Button("Open") {
                                privacy.openSettingsLink(link)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            if let status = privacy.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 560, height: 470)
        .onAppear {
            privacy.refreshAll()
        }
    }
}
