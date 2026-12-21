import SwiftUI

struct DisplayDownscaleView: View {
    @EnvironmentObject private var displayManager: DisplayManager
    @ObservedObject private var mirroredMode = MirroredModeService.shared
    @Environment(\.dismiss) private var dismiss

    @State private var busyDisplayID: CGDirectDisplayID?
    @State private var errorMessage: String?

    private var externalDisplays: [DisplayInfo] {
        displayManager.displays.filter { !$0.isBuiltin }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Display Downscale (Extra Space)")
                        .font(.title3.weight(.semibold))
                    Text("KDE-style <100% scaling for external monitors — fits more on 1080p/1440p screens.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if externalDisplays.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "display.trianglebadge.exclamationmark")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("No external displays connected")
                        .font(.subheadline.weight(.medium))
                    Text("Plug in an external monitor to unlock 90%, 85%, 75%, or 67% scaling.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(externalDisplays, id: \.displayID) { display in
                            displayCard(display)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }

            Text("Uses a hidden HiDPI virtual mirror — zero sudo and automatically restores when you pick 100% or quit Navaja. On 1080p panels, small text looks slightly softer below 100% (85% or 75% is the sweet spot).")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 500)
    }

    private func displayCard(_ display: DisplayInfo) -> some View {
        let (nativeW, nativeH) = display.nativeResolution
        let presets = DisplayDownscaleCore.presets(nativeWidth: nativeW, nativeHeight: nativeH)
        let currentLogical = mirroredMode.currentLooksLike(for: display.displayID)
        let activePercent = currentLogical.flatMap {
            DisplayDownscaleCore.matchingPercent(
                nativeWidth: nativeW,
                nativeHeight: nativeH,
                logicalWidth: $0.width,
                logicalHeight: $0.height
            )
        }
        let isMirrored = mirroredMode.isActive(for: display.displayID)
        let isBusy = busyDisplayID == display.displayID

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "display")
                    .foregroundStyle(isMirrored ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(display.name)
                        .font(.headline)
                    Text("Native \(nativeW)×\(nativeH)" + (currentLogical.map { "  ·  Active \($0.width)×\($0.height)" } ?? ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isBusy {
                    ProgressView().controlSize(.small)
                } else if isMirrored {
                    Button("Restore 100%") {
                        apply(preset: nil, to: display)
                    }
                    .controlSize(.small)
                }
            }

            if presets.count <= 1 {
                Text("This display's native resolution is already near WindowServer's 8K HiDPI backing limit, so further downscaling isn't available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    ForEach(presets) { preset in
                        let selected = preset.isNative ? !isMirrored : (activePercent == preset.percent)
                        Button {
                            apply(preset: preset.isNative ? nil : preset, to: display)
                        } label: {
                            VStack(spacing: 2) {
                                Text(preset.isNative ? "100%" : "\(preset.percent)%")
                                    .font(.callout.weight(selected ? .semibold : .regular))
                                Text(preset.resolutionLabel)
                                    .font(.system(size: 10))
                                    .foregroundStyle(selected ? .white.opacity(0.85) : .secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(selected ? Color.accentColor : Color.primary.opacity(0.06))
                            .foregroundStyle(selected ? .white : .primary)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                        .help(preset.detailLabel)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func apply(preset: DisplayDownscaleCore.PresetOption?, to display: DisplayInfo) {
        busyDisplayID = display.displayID
        errorMessage = nil
        Task {
            defer { busyDisplayID = nil }
            if let preset {
                let ok = await mirroredMode.apply(display: display, width: preset.width, height: preset.height)
                if !ok {
                    errorMessage = "Could not apply \(preset.percent)% (\(preset.resolutionLabel)) on \(display.name)."
                }
            } else {
                let ok = await mirroredMode.restore(display: display)
                if ok {
                    mirroredMode.forgetSaved(for: display)
                } else {
                    errorMessage = "Could not restore native mode on \(display.name)."
                }
            }
        }
    }
}
