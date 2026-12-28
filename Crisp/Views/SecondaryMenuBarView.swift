import AppKit
import SwiftUI

/// Collapsible floating pill bar below the menu bar showing hidden app and system icons.
struct SecondaryMenuBarView: View {
    @ObservedObject private var hiding = MenuBarHideService.shared

    var body: some View {
        HStack(spacing: SecondaryMenuBarCore.itemSpacing) {
            if hiding.secondaryBarItems.isEmpty {
                Text("No hidden icons running")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: SecondaryMenuBarCore.itemSpacing) {
                        ForEach(hiding.secondaryBarItems) { item in
                            Button {
                                hiding.activateSecondaryBarItem(item)
                            } label: {
                                iconView(for: item)
                                    .frame(width: SecondaryMenuBarCore.itemWidth, height: 28)
                                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(SecondaryBarItemButtonStyle())
                            .help(item.name)
                            .contextMenu {
                                Button("Show in Main Menu Bar") {
                                    hiding.unhide(id: item.id)
                                }
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
            }

            Divider()
                .frame(height: 18)

            Button {
                hiding.revealInTopBarTemporarily()
            } label: {
                Text("Top Bar")
                    .font(.caption)
                    .fontWeight(.medium)
                    .lineLimit(1)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Temporarily show all hidden icons in the top menu bar")
        }
        .padding(.horizontal, SecondaryMenuBarCore.horizontalPadding)
        .frame(height: SecondaryMenuBarCore.barHeight)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onHover { hovering in
            hiding.secondaryBarHoverChanged(hovering)
        }
    }

    @ViewBuilder
    private func iconView(for item: SecondaryMenuBarItem) -> some View {
        if item.isSystem {
            Image(systemName: item.symbol ?? "menubar.rectangle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.primary)
        } else if let image = hiding.secondaryBarAppIcon(bundleID: item.id) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 20, height: 20)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
    }
}

private struct SecondaryBarItemButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(configuration.isPressed ? Color.primary.opacity(0.16) : Color.primary.opacity(0.05))
            )
    }
}
