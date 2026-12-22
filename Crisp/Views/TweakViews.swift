import SwiftUI

/// The small tweaks' rows in Settings > Tools & Modules.
struct TweakRows: View {
    @ObservedObject private var modules = ModuleStore.shared
    @ObservedObject private var music = MusicBlockerService.shared
    @ObservedObject private var input = InputTweaksService.shared
    @ObservedObject private var closing = QuitOnCloseService.shared
    @ObservedObject private var bluetooth = BluetoothSleepService.shared

    var body: some View {
        if modules.isEnabled("music-blocker") || music.isEnabled {
            CenteredToggle(title: "Stop Music Opening by Itself", detail: Text("Closes Music if a play key or headphones open it"), isOn: $music.isEnabled)
            if music.isEnabled {
                Picker("Block Music", selection: $music.always) {
                    Text("When It Opens by Itself").tag(false)
                    Text("Always").tag(true)
                }
                LabeledContent("Open Instead") {
                    AppMenu(title: music.player.map { Text(verbatim: AppName.of($0)) } ?? Text("Nothing"), none: { music.player = nil }) { music.player = $0 }
                }
            }
        }
        if modules.isEnabled("quit-guard") || input.protectsQuit || input.protectsClose {
            CenteredToggle(title: "Protect ⌘Q", detail: Text("Press twice, or hold, to quit"), isOn: $input.protectsQuit)
            CenteredToggle(title: "Protect ⌘W", detail: Text("Press twice, or hold, to close a window or tab"), isOn: $input.protectsClose)
            if input.protectsQuit || input.protectsClose {
                Picker("Protect", selection: $input.onlyChosenApps) {
                    Text("All Apps").tag(false)
                    Text("Chosen Apps").tag(true)
                }
                if input.onlyChosenApps { AppList(title: "Protected Apps", apps: $input.chosenApps) }
                access(input.needsAccess)
            }
        }
        if modules.isEnabled("quit-on-close") || closing.isEnabled {
            CenteredToggle(title: "Quit on Last Window", detail: Text("Quits an app when you close its last window. It can still ask to save."), isOn: $closing.isEnabled)
            if closing.isEnabled {
                AppList(title: "Leave These Open", apps: $closing.keptApps)
                access(closing.needsAccess)
            }
        }
        if modules.isEnabled("green-button") || input.greenButtonFills {
            CenteredToggle(title: "Green Button Fills the Screen", detail: Text("Click again to go back. Hold ⌥ for full screen."), isOn: $input.greenButtonFills)
            if input.greenButtonFills { access(input.needsAccess) }
        }
        if modules.isEnabled("finder-keys") || input.cutsInFinder || input.renamesWithF2 {
            CenteredToggle(title: "Cut and Paste Files", detail: Text("In Finder, ⌘X then ⌘V moves files instead of copying them"), isOn: $input.cutsInFinder)
            CenteredToggle(title: "Rename with F2", detail: Text("In Finder. On a MacBook keyboard, hold fn too."), isOn: $input.renamesWithF2)
            if input.cutsInFinder || input.renamesWithF2 { access(input.needsAccess) }
        }
        if BluetoothSleepService.isAvailable, modules.isEnabled("bluetooth-sleep") || bluetooth.isEnabled {
            CenteredToggle(title: "Bluetooth Off During Sleep", detail: Text("Stops headphones from connecting while the Mac sleeps"), isOn: $bluetooth.isEnabled)
            if bluetooth.isEnabled {
                CenteredToggle(title: "Even with a Bluetooth Keyboard or Mouse", detail: Text("They won't be able to wake the Mac"), isOn: $bluetooth.evenWithKeyboard)
                AccessNote(isNeeded: bluetooth.isDenied, text: "Allow Navaja under Privacy & Security > Bluetooth.", pane: "Privacy_Bluetooth")
            }
        }
    }

    private func access(_ needed: Bool) -> some View { AccessNote(isNeeded: needed) }
}

/// Shown under a setting that is on but not allowed to work yet.
struct AccessNote: View {
    let isNeeded: Bool
    var text: LocalizedStringKey = "Allow Navaja under Privacy & Security > Accessibility."
    var pane = "Privacy_Accessibility"

    var body: some View {
        if isNeeded {
            HStack {
                Label(text, systemImage: "hand.raised").foregroundStyle(.orange)
                Spacer()
                Button("Open Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
                }
            }
        }
    }
}

@MainActor
private enum AppName {
    static func of(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

/// Picks an app from the open ones or from the Applications folder.
private struct AppMenu: View {
    let title: Text
    var none: (() -> Void)?
    let choose: (String) -> Void

    var body: some View {
        Menu {
            if let none {
                Button("Nothing", action: none)
                Divider()
            }
            ForEach(open, id: \.self) { id in Button { choose(id) } label: { Text(verbatim: AppName.of(id)) } }
            Divider()
            Button("Other…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.application]
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier { choose(id) }
            }
        } label: { title }
        .fixedSize()
    }

    private var open: [String] {
        Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
            .subtracting(["com.apple.finder"]).sorted { AppName.of($0).localizedCompare(AppName.of($1)) == .orderedAscending }
    }
}

/// A list of apps, tucked away until opened. Apps that are not installed stay saved but are not shown.
struct AppList: View {
    let title: LocalizedStringKey
    @Binding var apps: [String]

    var body: some View {
        let installed = apps.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        DisclosureGroup {
            ForEach(installed, id: \.self) { id in
                HStack {
                    Text(verbatim: AppName.of(id))
                    Spacer()
                    Button { apps.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Remove \(AppName.of(id))"))
                }
            }
            AppMenu(title: Text("Add App")) { if !apps.contains($0) { apps.append($0) } }
        } label: {
            LabeledContent(title) { Text("\(installed.count)").foregroundStyle(.secondary) }
        }
    }
}
