import SwiftUI

/// Compact UI for scanning and trashing regenerable developer build folders.
struct ArtifactPurgerView: View {
    @ObservedObject private var purger = ArtifactPurgerService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Project Artifact Purger")
                        .font(.title3.weight(.semibold))
                    Text("Find stale node_modules, target, .build, .venv, DerivedData, and dist folders.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                Button("Choose Folder…") { purger.chooseFolderAndScan() }
                    .disabled(purger.isScanning)
                Button("Rescan") { purger.scan() }
                    .disabled(purger.isScanning)
                Spacer()
                if purger.isScanning {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { purger.cancelScan() }
                        .controlSize(.small)
                }
            }

            if purger.artifacts.isEmpty && !purger.isScanning {
                ContentUnavailableView(
                    "No artifacts found",
                    systemImage: "shippingbox",
                    description: Text(purger.statusMessage ?? "Click Rescan or choose a project folder.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(purger.artifacts) { artifact in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "\(artifact.projectName) / \(artifact.name)")
                                .fontWeight(.medium)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(verbatim: artifact.url.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.head)
                        }
                        Spacer()
                        Text(AppUninstallerService.formatBytes(artifact.bytes))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button("Reveal") { purger.reveal(artifact) }
                            .controlSize(.small)
                        Button("Trash") { purger.moveToTrash(artifact) }
                            .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }

            if let status = purger.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 650, height: 480)
        .onAppear {
            if purger.artifacts.isEmpty && !purger.isScanning {
                purger.scan()
            }
        }
    }
}
