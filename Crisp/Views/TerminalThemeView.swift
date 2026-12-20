import SwiftUI

/// Compact theme gallery for Ghostty and Apple Terminal.app with live ANSI swatches.
struct TerminalThemeView: View {
    @ObservedObject private var service = TerminalThemeService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Terminal Themes")
                        .font(.title3.weight(.semibold))
                    Text("Preview and install curated color schemes for Ghostty or Terminal.app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            List(TerminalThemeService.themes) { theme in
                HStack(spacing: 12) {
                    previewCard(theme)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(theme.name)
                            .font(.body.weight(.medium))
                        HStack(spacing: 3) {
                            ForEach(Array(theme.palette.prefix(8).enumerated()), id: \.offset) { _, hex in
                                Circle()
                                    .fill(Color(nsColor: TerminalThemeService.nsColor(from: hex)))
                                    .frame(width: 10, height: 10)
                            }
                        }
                    }
                    Spacer()
                    Button("Terminal.app") {
                        service.openInTerminalApp(theme)
                    }
                    .controlSize(.small)
                    Button("Save Ghostty") {
                        service.saveGhosttyThemeFile(theme)
                    }
                    .controlSize(.small)
                    Button("Copy") {
                        service.copyGhosttyConfig(theme)
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 4)
            }
            .listStyle(.inset)

            if let status = service.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 650, height: 470)
    }

    private func previewCard(_ theme: TerminalThemeService.Theme) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "$ ls")
                .foregroundStyle(Color(nsColor: TerminalThemeService.nsColor(from: theme.foreground)))
            Text(verbatim: "navaja")
                .foregroundStyle(Color(nsColor: TerminalThemeService.nsColor(from: theme.palette[4])))
        }
        .font(.system(size: 10, design: .monospaced))
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(width: 72, alignment: .leading)
        .background(Color(nsColor: TerminalThemeService.nsColor(from: theme.background)), in: RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}
