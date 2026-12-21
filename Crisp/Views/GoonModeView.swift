import SwiftUI

/// Hidden local-only privacy guard sheet ("GoonMode").
/// Revealed only by typing "goon" or "discreet" in the Command Palette.
struct GoonModeView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var service = GoonModeService.shared
    @State private var customKeywordsDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("GoonerDash", systemImage: "eye.slash.fill")
                    .font(.system(size: 16, weight: .black, design: .rounded))
                Spacer()
                Text(service.isActive ? "● LIVE" : "STEALTH")
                    .font(.caption2.weight(.heavy))
                    .tracking(1.0)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(service.isActive ? Color.green.opacity(0.18) : Color.pink.opacity(0.15))
                    .foregroundStyle(service.isActive ? Color.green : Color.pink)
                    .clipShape(Capsule())
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            // Minimalist "Keep Calm and Goon On" poster banner
            VStack(spacing: 3) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.bottom, 1)
                Text("KEEP CALM")
                    .font(.system(size: 14, weight: .black, design: .rounded))
                    .tracking(2.2)
                    .foregroundStyle(.white)
                Text("AND")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(3.0)
                    .foregroundStyle(.white.opacity(0.8))
                Text("GOON ON")
                    .font(.system(size: 14, weight: .black, design: .rounded))
                    .tracking(2.2)
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.12, blue: 0.24),
                        Color(red: 0.42, green: 0.14, blue: 0.28),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 1)
            )

            HStack(spacing: 8) {
                statusBadge("Headphones", ok: service.headphonesConnected, onText: "Connected", offText: "None")
                statusBadge("Audio", ok: !service.outputMuted, onText: "Live", offText: "Muted")
                statusBadge("Webcam", ok: !service.webcamActive, onText: "Off", offText: "ACTIVE")
                if service.isActive {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Session")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(GoonModeCore.formatElapsed(service.elapsedSeconds))
                            .font(.caption.monospacedDigit().weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            if let alert = service.alertMessage {
                Text(alert)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(service.webcamActive ? Color.red : Color.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background((service.webcamActive ? Color.red : Color.orange).opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Auto-detect in frontmost browser (Safari/Chrome/Brave/Arc/Edge)", isOn: $service.config.autoDetectEnabled)
                Toggle("Mute audio if no headphones are connected", isOn: $service.config.muteIfNoHeadphones)
                Toggle("Alert & mute immediately on headphone disconnect", isOn: $service.config.alertOnHeadphoneDisconnect)
                Toggle("Mute microphone while active", isOn: $service.config.muteMic)
                Toggle("Warn if webcam is active (CoreMediaIO, zero permission)", isOn: $service.config.checkWebcam)
                Toggle("Save local session stats (count & duration only)", isOn: $service.config.trackStats)

                HStack {
                    Text("Dim level")
                        .font(.subheadline)
                    Slider(value: $service.config.targetDimLevel, in: 0...0.85, step: 0.05)
                    Text("\(Int(round(service.config.targetDimLevel * 100)))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 36, alignment: .trailing)
                }
            }

            if service.config.trackStats || service.stats.sessionCount > 0 {
                HStack(spacing: 10) {
                    statCell("Sessions", "\(service.stats.sessionCount)")
                    statCell("Avg", GoonModeCore.formatElapsed(service.stats.averageSeconds))
                    statCell("Best", GoonModeCore.formatElapsed(service.stats.longestSeconds))
                    statCell("Total", GoonModeCore.formatElapsed(service.stats.totalSeconds))
                    Button("Clear") {
                        service.clearStats()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(service.stats.sessionCount == 0)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Extra local domain keywords (comma-separated, never logged)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("e.g. example1, example2", text: $customKeywordsDraft)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: customKeywordsDraft) { _, newValue in
                        service.config.customKeywords = GoonModeCore.normalizeCustomKeywords(newValue)
                    }
            }

            Text("Zero history, zero disk logs, zero network. macOS cannot forcibly shut off another app's camera, so GoonMode warns you immediately if one turns on.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Button {
                dismiss()
                BossKeyService.shared.activate()
            } label: {
                VStack(spacing: 2) {
                    Text("EMERGENCY")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .tracking(2.0)
                        .foregroundStyle(.white.opacity(0.9))
                    Label("BOSS / WIFE / GF MODE", systemImage: "exclamationmark.octagon.fill")
                        .font(.system(size: 16, weight: .black, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.90, green: 0.14, blue: 0.14), Color(red: 0.65, green: 0.05, blue: 0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color(red: 0.98, green: 0.80, blue: 0.08), lineWidth: 2.5)
                )
                .shadow(color: Color.red.opacity(0.35), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Emergency Boss Mode")

            HStack(spacing: 8) {
                Button("Emergency Clean (60s)") {
                    dismiss()
                    ScreenCleanerService.shared.start()
                    KeyboardCleanService.shared.lock(seconds: 60)
                }
                .buttonStyle(.bordered)

                Spacer()
                if service.isActive {
                    Button("Exit & Restore") {
                        service.deactivate()
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Activate Now") {
                        service.activate(triggeredByAutoDetect: false)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(16)
        .frame(width: 470)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.06, blue: 0.13),
                    Color(red: 0.13, green: 0.07, blue: 0.17),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .preferredColorScheme(.dark)
        .onAppear {
            customKeywordsDraft = service.config.customKeywords.joined(separator: ", ")
            service.refreshStatus()
        }
    }

    private func statCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.monospacedDigit().weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusBadge(_ title: String, ok: Bool, onText: String, offText: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(ok ? onText : offText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ok ? Color.primary : Color.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
