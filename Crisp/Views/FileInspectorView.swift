import SwiftUI

/// Compact read-only modal sheet to inspect code signature, notarization, quarantine, and SHA-256 checksum.
struct FileInspectorView: View {
    @ObservedObject private var inspector = FileInspectorService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("File Signature & SHA-256")
                        .font(.title3.weight(.semibold))
                    Text("Read-only check for apps, DMGs, and installers. Never modifies files.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack {
                Button("Choose File or App…") {
                    inspector.chooseAndInspect()
                }
                .disabled(inspector.isInspecting)
                if inspector.isInspecting {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
            }

            if let report = inspector.report {
                Form {
                    Section("File") {
                        LabeledContent("Name", value: report.fileName)
                        if let size = report.fileSizeBytes {
                            LabeledContent("Size", value: AppUninstallerService.formatBytes(size))
                        }
                        LabeledContent("Quarantine", value: report.isQuarantined ? "Downloaded (quarantined)" : "Not quarantined")
                    }
                    Section("Signature & Gatekeeper") {
                        LabeledContent("Signature", value: report.codeSignatureSummary)
                        if let team = report.teamIdentifier {
                            LabeledContent("Team ID") {
                                Text(verbatim: team).font(.caption.monospaced())
                            }
                        }
                        Text(report.gatekeeperSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if let sha = report.sha256 {
                        Section("SHA-256 Checksum") {
                            HStack(spacing: 8) {
                                Text(verbatim: sha)
                                    .font(.caption2.monospaced())
                                    .textSelection(.enabled)
                                    .lineLimit(2)
                                Spacer()
                                Button("Copy") { inspector.copySHA256() }
                                    .controlSize(.small)
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            } else if !inspector.isInspecting {
                ContentUnavailableView(
                    "No file selected",
                    systemImage: "checkmark.shield",
                    description: Text("Pick any .app, .dmg, .pkg, or binary to verify its signature and SHA-256.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let status = inspector.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 580, height: 470)
    }
}
