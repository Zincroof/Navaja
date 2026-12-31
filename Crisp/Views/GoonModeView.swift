import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Hidden local-only privacy guard sheet ("GoonMode").
/// Revealed only by typing "goon" or "discreet" in the Command Palette.
struct GoonModeView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var service = GoonModeService.shared
    @AppStorage("navaja.goonMode.customBackgroundPath") private var customBackgroundPath = ""
    @AppStorage("navaja.goonMode.customBackgroundOpacity") private var customBackgroundOpacity = 0.35
    @AppStorage("navaja.goonMode.windowOpacity") private var windowOpacity = 1.0
    @AppStorage("navaja.goonMode.alwaysOnTop") private var alwaysOnTop = false
    @AppStorage("navaja.goonMode.dashboardWidth") private var dashboardWidth = 470.0
    @State private var customKeywordsDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 6) {
                HStack {
                    Text(service.isActive ? "● LIVE" : "STEALTH")
                        .font(.caption2.weight(.heavy))
                        .tracking(1.0)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(service.isActive ? Color.green.opacity(0.18) : Color.pink.opacity(0.15))
                        .foregroundStyle(service.isActive ? Color.green : Color.pink)
                        .clipShape(Capsule())
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }

                if let logo = Self.loadLogoImage() {
                    Image(nsImage: logo)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                        .accessibilityLabel("GoonerDash")
                } else {
                    Text("GoonerDash")
                        .font(.system(size: 26, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.9), radius: 0, x: 2, y: 2)
                }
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
                            .foregroundStyle(.white.opacity(0.75))
                        Text(GoonModeCore.formatElapsed(service.elapsedSeconds))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.black.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(.white.opacity(0.15), lineWidth: 1)
                    )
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
                        .foregroundStyle(.white)
                    Slider(value: $service.config.targetDimLevel, in: 0...0.85, step: 0.05)
                    Text("\(Int(round(service.config.targetDimLevel * 100)))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 36, alignment: .trailing)
                }
            }
            .padding(10)
            .background(Color.black.opacity(0.42))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            )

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
                .padding(10)
                .background(Color.black.opacity(0.48))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(.white.opacity(0.15), lineWidth: 1)
                )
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

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Toggle("Always on top", isOn: $alwaysOnTop)
                        .font(.caption)
                    Spacer()
                }
                HStack {
                    Text("Transparency")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 82, alignment: .leading)
                    Slider(value: $windowOpacity, in: 0.35...1.0, step: 0.05)
                    Text("\(Int(round(windowOpacity * 100)))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 34, alignment: .trailing)
                }
                HStack {
                    Text("Size")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 82, alignment: .leading)
                    Slider(value: $dashboardWidth, in: 360...620, step: 10)
                    Text("\(Int(dashboardWidth))pt")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 42, alignment: .trailing)
                }
            }
            .padding(10)
            .background(Color.black.opacity(0.42))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            )

            HStack(spacing: 8) {
                Button("Choose Local Image…") {
                    chooseCustomBackground()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                if !customBackgroundPath.isEmpty {
                    Slider(value: $customBackgroundOpacity, in: 0.1...0.85, step: 0.05)
                    Button("Reset BG") {
                        customBackgroundPath = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Spacer()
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
        .frame(width: CGFloat(dashboardWidth))
        .background(vaporwaveBackdrop)
        .background(WindowConfigurator(alpha: windowOpacity, alwaysOnTop: alwaysOnTop))
        .preferredColorScheme(.dark)
        .onAppear {
            customKeywordsDraft = service.config.customKeywords.joined(separator: ", ")
            service.refreshStatus()
        }
    }

    @ViewBuilder
    private var vaporwaveBackdrop: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.11, green: 0.04, blue: 0.18),
                    Color(red: 0.24, green: 0.07, blue: 0.29),
                    Color(red: 0.44, green: 0.10, blue: 0.36),
                    Color(red: 0.10, green: 0.04, blue: 0.14),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let horizonY = h * 0.72
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.99, green: 0.88, blue: 0.28), Color(red: 0.98, green: 0.44, blue: 0.52), Color(red: 0.75, green: 0.15, blue: 0.83)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .opacity(0.38)
                        .frame(width: min(w, h) * 0.52, height: min(w, h) * 0.52)
                        .position(x: w * 0.5, y: horizonY - h * 0.08)

                    Path { path in
                        path.move(to: CGPoint(x: 0, y: horizonY))
                        path.addLine(to: CGPoint(x: w, y: horizonY))
                        for i in -3...3 {
                            path.move(to: CGPoint(x: w * 0.5, y: horizonY))
                            path.addLine(to: CGPoint(x: w * 0.5 + CGFloat(i) * (w * 0.35), y: h))
                        }
                        for step in [0.06, 0.13, 0.21, 0.28] {
                            let y = horizonY + h * step
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: w, y: y))
                        }
                    }
                    .stroke(Color(red: 0.96, green: 0.45, blue: 0.71).opacity(0.28), lineWidth: 1)
                }
            }
            if !customBackgroundPath.isEmpty, let nsImage = NSImage(contentsOfFile: customBackgroundPath) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .opacity(customBackgroundOpacity)
                    .allowsHitTesting(false)
            }
        }
        .clipped()
    }

    private static func loadLogoImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "goonerdash_logo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return nil
    }

    private func chooseCustomBackground() {
        let panel = NSOpenPanel()
        panel.title = "Choose a local background image"
        panel.allowedContentTypes = [.image]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            customBackgroundPath = url.path
        }
    }

    private func statCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.72))
            Text(value)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusBadge(_ title: String, ok: Bool, onText: String, offText: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.75))
            Text(ok ? onText : offText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ok ? Color.white : Color.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.black.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(.white.opacity(0.15), lineWidth: 1)
        )
    }
}

private struct WindowConfigurator: NSViewRepresentable {
    let alpha: Double
    let alwaysOnTop: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            apply(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            apply(to: nsView.window)
        }
    }

    private func apply(to window: NSWindow?) {
        guard let window else { return }
        let clamped = min(max(alpha, 0.35), 1.0)
        window.alphaValue = CGFloat(clamped)
        window.level = alwaysOnTop ? .floating : .normal
    }
}

