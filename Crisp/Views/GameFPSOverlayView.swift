import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Clean opt-in configuration sheet for Apple's built-in Metal Performance HUD.
struct GameFPSOverlayView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var service = GameFPSOverlayService.shared

    private let cornerColumns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Game FPS Overlay", systemImage: "speedometer")
                    .font(.headline)
                Spacer()
                Text(service.isEnabled ? "Active" : "Zero permissions")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(service.isEnabled ? Color.green : Color.secondary)
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            VStack(alignment: .leading, spacing: 8) {
                Toggle(
                    "Show Metal FPS HUD on games",
                    isOn: Binding(
                        get: { service.isEnabled },
                        set: { service.setEnabled($0) }
                    )
                )
                .disabled(service.isWorking)

                Text("Uses macOS's built-in Metal Performance HUD for exact live FPS, frame time, and GPU stats on native Mac, Steam, Whisky, and CrossOver games — zero permissions and zero Navaja overhead.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(service.isEnabled ? Color.green.opacity(0.08) : Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(service.isEnabled ? Color.green.opacity(0.25) : Color.secondary.opacity(0.18))
            )

            VStack(alignment: .leading, spacing: 6) {
                Text("Corner position")
                    .font(.subheadline.weight(.medium))
                LazyVGrid(columns: cornerColumns, spacing: 6) {
                    ForEach(GameFPSOverlayCore.Corner.allCases) { corner in
                        let selected = service.config.corner == corner
                        Button {
                            service.config.corner = corner
                        } label: {
                            Text(corner.label)
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(selected ? Color.accentColor : Color.secondary.opacity(0.12))
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Compact FPS counter only", isOn: $service.config.minimalFPSOnly)
                Toggle("Disable automatically when Navaja quits", isOn: $service.config.restoreOnQuit)
            }

            if let message = service.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack {
                Text("Shift+F9 hides/shows inside supported games.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Test on one game…") {
                    chooseAndLaunchGame()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .frame(width: 390)
        .onAppear {
            service.refreshStatus()
        }
    }

    private func chooseAndLaunchGame() {
        let panel = NSOpenPanel()
        panel.title = "Choose a game to launch with FPS HUD"
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url {
            service.launchGame(url: url)
        }
    }
}
