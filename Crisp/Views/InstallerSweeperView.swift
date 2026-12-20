import SwiftUI

/// Compact UI for finding and trashing leftover .dmg, .pkg, .iso, and .xip installers.
struct InstallerSweeperView: View {
    @ObservedObject private var sweeper = InstallerSweeperService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Leftover Installers")
                        .font(.title3.weight(.semibold))
                    Text("Forgotten .dmg, .pkg, .iso, and .xip files in Downloads and Desktop.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack {
                Button("Rescan") { sweeper.scan() }
                    .disabled(sweeper.isScanning)
                if sweeper.isScanning {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                if !sweeper.items.isEmpty {
                    Button("Move All to Trash") {
                        sweeper.moveAllToTrash()
                    }
                    .disabled(sweeper.isScanning)
                }
            }

            if sweeper.items.isEmpty && !sweeper.isScanning {
                ContentUnavailableView(
                    "All clean",
                    systemImage: "tray",
                    description: Text(sweeper.statusMessage ?? "No leftover installers found.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(sweeper.items) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.name)
                                .fontWeight(.medium)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            HStack(spacing: 6) {
                                Text(verbatim: item.folderName)
                                if let date = item.modifiedDate {
                                    Text(verbatim: "·")
                                    Text(date, style: .date)
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(AppUninstallerService.formatBytes(item.bytes))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button("Reveal") { sweeper.reveal(item) }
                            .controlSize(.small)
                        Button("Trash") { sweeper.moveToTrash(item) }
                            .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }

            if let status = sweeper.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 620, height: 470)
        .onAppear {
            if sweeper.items.isEmpty && !sweeper.isScanning {
                sweeper.scan()
            }
        }
    }
}
