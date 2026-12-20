import SwiftUI
import UniformTypeIdentifiers

/// Settings > Sound.
struct AdvancedSoundTab: View {
    @ObservedObject private var service = SoundService.shared
    @State private var choosesHeadphones = false
    @State private var importFailed = false

    var body: some View {
        Form {
            if service.isSupported {
                if service.seemsBlocked { SoundAccessRow() }
                if let output = service.current { outputSection(output) }
                Section {
                    if service.apps.isEmpty { Text("Apps appear here while they play sound.").foregroundStyle(.secondary) }
                    ForEach(service.apps) { app in
                        AppVolumeRow(app: app, showsOutput: true)
                    }
                } header: {
                    Text("Apps")
                } footer: {
                    footer("macOS asks once for permission to hear other apps' sound, the first time you change something here. It is changed on this Mac as it plays, and never recorded or sent.")
                }
            } else {
                Text("Volume per app needs macOS 14.2 or later.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
        .task { await service.refreshWhileOpen() }
        .sheet(isPresented: $choosesHeadphones) {
            HeadphonePicker { name in
                if let output = service.current { change(output) { $0.profile = .named(name) } }
            }
        }
        .alert("No Equalizer Settings in This File", isPresented: $importFailed) {} message: {
            Text("Choose a parametric EQ text file, as AutoEq and Equalizer APO write them.")
        }
    }

    @ViewBuilder private func outputSection(_ output: SoundService.Output) -> some View {
        let sound = service.sound(of: output)
        Section {
            CenteredRow(title: "Volume Boost", detail: Text("Louder than the Mac's own maximum")) {
                HStack(spacing: 8) {
                    Slider(value: Binding(get: { sound.boost }, set: { new in change(output) { $0.boost = new < 1.04 ? 1 : new } }),
                           in: 1...SoundService.loudestOutput).tint(sound.boost > 1 ? .red : nil).frame(width: 190).accessibilityLabel("Volume Boost")
                    Text(sound.boost, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(width: 46, alignment: .trailing)
                }
            }
            CenteredToggle(title: "Volume Keys Go Past 100%",
                           detail: Text(AXIsProcessTrusted() ? "Up to 200%. The slider turns red past the Mac's own maximum." : "Needs Accessibility, which you can allow in the menu bar panel"),
                           isOn: Binding(get: { service.keysRaise }, set: { service.keysRaise = $0 && BoostNotice.sound.accept() }))
            if sound.boost > 2 {
                Text("High boosts can distort, and can be loud enough to harm hearing in headphones.")
                    .font(.caption).foregroundStyle(.orange)
            }
            Picker("Sound Profile", selection: Binding(get: { sound.profile }, set: { choice in change(output) { $0.profile = choice } })) {
                Text("Automatic").tag(ProfileChoice.automatic)
                Text("None").tag(ProfileChoice.flat)
                Text("Equalizer").tag(ProfileChoice.graphic)
                if case .named(let name) = sound.profile { Text(verbatim: name).tag(ProfileChoice.named(name)) }
                ForEach(service.imported.keys.sorted().filter { .named($0) != sound.profile }, id: \.self) {
                    Text(verbatim: $0).tag(ProfileChoice.named($0))
                }
            }
            HStack {
                Button("Choose Headphones…") { choosesHeadphones = true }
                Button("Import File…", action: importFile)
            }
            if sound.profile == .automatic, service.detectsHeadphones {
                if let match = service.match(for: output) {
                    Label("Recognized as \(match)", systemImage: "headphones").foregroundStyle(.secondary)
                } else {
                    Text("No profile is known for this device. Choose Equalizer to set your own.").foregroundStyle(.secondary)
                }
            }
            if sound.profile == .graphic {
                GraphicEqualizer(gains: Binding(get: { sound.graphic }, set: { gains in change(output) { $0.graphic = gains } }))
            }
            let profile = service.profile(for: output)
            if !profile.bands.isEmpty { ResponseCurve(profile: profile).frame(height: 90) }
            CenteredToggle(title: "Recognize Headphones", detail: Text("Uses the right profile when known headphones connect"),
                           isOn: $service.detectsHeadphones)
        } header: {
            Text(verbatim: output.name)
        } footer: {
            footer("Kept for this device, and back when it connects again. Over 6,000 headphone profiles come with the app, from the AutoEq project.")
        }
    }

    private func change(_ output: SoundService.Output, _ edit: (inout OutputSound) -> Void) {
        var sound = service.sound(of: output)
        edit(&sound)
        service.set(sound, of: output)
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let name = service.importProfile(url), let output = service.current {
            change(output) { $0.profile = .named(name) }
        } else {
            importFailed = true
        }
    }

    private func footer(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private extension SoundService {
    func refreshWhileOpen() async {
        while !Task.isCancelled {
            refresh()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }
}

private struct SoundAccessRow: View {
    var body: some View {
        CenteredRow(title: "macOS Is Not Sharing App Sound", detail: Text("Allow Navaja under System Audio Recording Only")) {
            Button("Open System Settings") { SoundService.openPrivacySettings() }
        }
    }
}

private struct AppVolumeRow: View {
    let app: SoundService.App
    var showsOutput = false
    @ObservedObject private var service = SoundService.shared

    var body: some View {
        let sound = service.sound(of: app.id)
        HStack(spacing: 8) {
            if let path = app.path {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 22, height: 22).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(verbatim: app.name).lineLimit(1).opacity(app.isPlaying ? 1 : 0.6)
                    Spacer(minLength: 4)
                    Text(sound.level, format: .percent.precision(.fractionLength(0))).font(.caption).monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    Button { change { $0.isMuted.toggle() } } label: {
                        Image(systemName: sound.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 18)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(sound.isMuted ? "Unmute" : "Mute")
                    Slider(value: Binding(get: { sound.level }, set: { level in
                        // 100% holds on a little, so that it is easy to find again.
                        change { $0.level = abs(level - 1) < 0.04 ? 1 : level; $0.isMuted = false }
                    }), in: 0...SoundService.loudestApp)
                    .controlSize(.small)
                    .tint(sound.level > 1 ? .red : nil)
                    .labelsHidden()
                    .accessibilityLabel(Text(verbatim: app.name))
                    if showsOutput {
                        Picker("Output", selection: Binding(get: { sound.output }, set: { output in change { $0.output = output } })) {
                            Text("Mac's Output").tag(String?.none)
                            Divider()
                            ForEach(service.outputs) { Text(verbatim: $0.name).tag(String?.some($0.id)) }
                        }
                        .labelsHidden()
                        .frame(width: 170)
                    }
                }
            }
        }
    }

    private func change(_ edit: (inout AppSound) -> Void) {
        var sound = service.sound(of: app.id)
        edit(&sound)
        service.set(sound, of: app)
    }
}

/// The volumes of what plays, in the panel. Looks only while it is open.
struct SoundPanelBlock: View {
    @ObservedObject var state: PanelSectionState
    @ObservedObject private var service = SoundService.shared
    let openPage: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if service.seemsBlocked {
                Text("macOS is not sharing app sound yet.").font(.callout).foregroundStyle(.secondary)
                Button("Open System Settings") { SoundService.openPrivacySettings() }
            }
            if service.apps.isEmpty { Text("Nothing is playing.").font(.callout).foregroundStyle(.secondary) }
            ForEach(service.apps) { AppVolumeRow(app: $0) }
            Button("Boost, Equalizer and Outputs…", action: openPage).buttonStyle(.link).font(.callout)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: state.showSound) { if state.showSound { await service.refreshWhileOpen() } }
    }
}

private struct GraphicEqualizer: View {
    @Binding var gains: [Double]

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(gains.indices, id: \.self) { index in
                    VStack(spacing: 4) {
                        Text(gains[index], format: .number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)))
                            .font(.caption2).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { gains[index] }, set: { gains[index] = abs($0) < 0.4 ? 0 : $0 }), in: -12...12)
                            .controlSize(.small).labelsHidden()
                            .frame(width: 110).rotationEffect(.degrees(-90)).frame(width: 24, height: 110)
                            .accessibilityLabel(Text(verbatim: Self.name(index) + " Hz"))
                        Text(verbatim: Self.name(index)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .monospacedDigit()
            Button("Reset") { gains = gains.map { _ in 0 } }.disabled(gains.allSatisfy { $0 == 0 })
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private static func name(_ index: Int) -> String {
        let frequency = Int(SoundProfile.graphicFrequencies[index])
        return frequency < 1000 ? "\(frequency)" : "\(frequency / 1000)k"
    }
}

/// What the profile does, from 20 Hz to 20 kHz.
private struct ResponseCurve: View {
    let profile: SoundProfile

    var body: some View {
        GeometryReader { geo in
            let values = (0...120).map { profile.response(at: 20 * pow(1000, Double($0) / 120)) - profile.preamp }
            let most = max(6, values.map(abs).max() ?? 6) * 1.1
            let points = values.enumerated().map { index, value in
                CGPoint(x: geo.size.width * Double(index) / 120, y: geo.size.height * (0.5 - value / most / 2))
            }
            Path { path in
                path.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
            }
            .stroke(.quaternary)
            Path { $0.addLines(points) }.stroke(.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

private struct HeadphonePicker: View {
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selection: String?
    @State private var names: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Search Headphones", text: $search).textFieldStyle(.roundedBorder)
            List(found, id: \.self, selection: $selection) { Text(verbatim: $0) }
                .frame(height: 320)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Use") {
                    if let selection { choose(selection) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(selection == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { names = SoundService.shared.headphoneNames }
    }

    private var found: [String] {
        let words = search.split(separator: " ")
        return words.isEmpty ? names : names.filter { name in words.allSatisfy { name.localizedCaseInsensitiveContains($0) } }
    }
}
