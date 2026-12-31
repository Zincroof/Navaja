import SwiftUI

/// On-demand folder size breakdown with proportional bars and quick drill-down.
struct DiskAnalyzerView: View {
    @ObservedObject private var analyzer = DiskAnalyzerService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Disk Space Analyzer")
                        .font(.title3.weight(.semibold))
                    Text(verbatim: analyzer.currentURL.path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                Button("Home") { analyzer.scanHome() }
                    .disabled(analyzer.isScanning)
                Button("Choose Folder…") { analyzer.chooseFolderAndScan() }
                    .disabled(analyzer.isScanning)
                if analyzer.currentURL.pathComponents.count > 1 {
                    Button("Up") {
                        analyzer.scan(url: analyzer.currentURL.deletingLastPathComponent())
                    }
                    .disabled(analyzer.isScanning)
                }
                Spacer()
                if analyzer.isScanning {
                    ProgressView()
                        .controlSize(.small)
                    Button("Cancel") { analyzer.cancelScan() }
                        .controlSize(.small)
                } else {
                    Button("Rescan") { analyzer.scan(url: analyzer.currentURL) }
                        .controlSize(.small)
                }
            }

            if analyzer.entries.isEmpty && !analyzer.isScanning {
                ContentUnavailableView(
                    "Nothing to show",
                    systemImage: "internaldrive",
                    description: Text(analyzer.statusMessage ?? String(localized: "Choose a folder to see what uses the space."))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(analyzer.entries) { entry in
                    let fraction = analyzer.totalBytes > 0 ? Double(entry.bytes) / Double(analyzer.totalBytes) : 0
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Image(systemName: entry.isDirectory ? "folder.fill" : "doc.fill")
                                .foregroundStyle(entry.isDirectory ? .secondary : .tertiary)
                            Text(verbatim: entry.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(AppUninstallerService.formatBytes(entry.bytes))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            if entry.isDirectory {
                                Button("Open") {
                                    analyzer.scan(url: entry.url)
                                }
                                .controlSize(.mini)
                                .disabled(analyzer.isScanning)
                            }
                            Button("Reveal") {
                                analyzer.reveal(entry)
                            }
                            .controlSize(.mini)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(Color.primary.opacity(0.08))
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(Color.accentColor.opacity(0.7))
                                    .frame(width: max(3, geo.size.width * min(max(fraction, 0), 1)))
                            }
                        }
                        .frame(height: 5)
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset)
            }

            if let status = analyzer.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 640, height: 500)
        .onAppear {
            if analyzer.entries.isEmpty && !analyzer.isScanning {
                analyzer.scanHome()
            }
        }
    }
}
