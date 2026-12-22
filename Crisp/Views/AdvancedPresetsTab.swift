import SwiftUI
import UniformTypeIdentifiers

/// Settings > Presets & Layout.
struct AdvancedPresetsTab: View {
    @ObservedObject private var rules = PresetRuleService.shared
    @ObservedObject private var presets = PresetService.shared
    @ObservedObject private var layout = LayoutGuardService.shared

    @AppStorage(ColorProfileKeeper.key) private var keepsProfiles = false

    var body: some View {
        Form {
            Section {
                ForEach(rules.rules) { rule in
                    HStack {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Self.title(rule.trigger))
                                if let also = Self.also(rule.extras) {
                                    Text(verbatim: also).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } icon: { Image(systemName: Self.symbol(rule.trigger)) }
                        Spacer()
                        Picker("Preset", selection: Binding(get: { rule.presetID }, set: { rules.setPreset($0, of: rule) })) {
                            Text("No Preset").tag(UUID?.none)
                            if let id = rule.presetID, !presets.presets.contains(where: { $0.id == id }) { Text("Deleted").tag(UUID?.some(id)) }
                            ForEach(presets.presets) { Text(verbatim: $0.name).tag(UUID?.some($0.id)) }
                        }
                        .labelsHidden().fixedSize()
                        extrasMenu(rule)
                        Button { rules.remove(rule) } label: { Image(systemName: "minus.circle.fill") }
                            .buttonStyle(.borderless).accessibilityLabel("Remove")
                    }
                }
                Menu("Add Rule") {
                    Button("While an App Is Open…", action: chooseApp)
                    Button("When These Displays Are Connected") { rules.add(rules.currentDisplays()) }
                    Button("On Battery") { rules.add(.battery) }
                    Button("On Power Adapter") { rules.add(.adapter) }
                }
                .fixedSize()
            } header: {
                Text("Automatic Setups")
            } footer: {
                footer("A rule applies its preset when it starts to be true. When an app's rule ends, the displays go back to how they were. With Also, a rule can keep the Mac awake or use Battery Mode for as long as it is true, or switch the sound output once.")
            }
            Section {
                CenteredToggle(title: "Keep My Display Arrangement",
                               detail: Text("Puts displays back if macOS moves them after a reconnect or sleep"), isOn: $layout.isEnabled)
                CenteredToggle(title: "Keep Color Profiles", detail: Text("Puts a display's color profile back if it changed during sleep"), isOn: $keepsProfiles)
            } header: {
                Text("Layout")
            } footer: {
                footer("Remembers places and resolutions for each set of displays. Arrange them as usual; what you change while they stay connected becomes the new arrangement.")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
    }

    private func extrasMenu(_ rule: PresetRule) -> some View {
        let extras = rule.extras ?? .init()
        func change(_ edit: (inout PresetRule.Extras) -> Void) {
            var new = extras
            edit(&new)
            rules.setExtras(new, of: rule)
        }
        return Menu("Also") {
            if !KeepAwakeService.isDisabledByPolicy {
                Toggle("Keep Awake", isOn: Binding(get: { extras.keepsAwake }, set: { on in change { $0.keepsAwake = on } }))
            }
            Toggle("Battery Mode", isOn: Binding(get: { extras.usesBatteryMode }, set: { on in change { $0.usesBatteryMode = on } }))
            Menu("Switch Sound To") {
                Toggle("Don't Switch", isOn: Binding(get: { extras.output == nil }, set: { _ in change { $0.output = nil; $0.outputName = nil } }))
                Divider()
                ForEach(PresetRuleService.outputs(), id: \.uid) { output in
                    Toggle(isOn: Binding(get: { extras.output == output.uid },
                                         set: { _ in change { $0.output = output.uid; $0.outputName = output.name } })) { Text(verbatim: output.name) }
                }
            }
        }
        .fixedSize()
    }

    private static func also(_ extras: PresetRule.Extras?) -> String? {
        guard let extras else { return nil }
        var parts: [String] = []
        if extras.keepsAwake { parts.append(String(localized: "Keep Awake")) }
        if extras.usesBatteryMode { parts.append(String(localized: "Battery Mode")) }
        if let name = extras.outputName { parts.append(String(localized: "Sound to \(name)")) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        rules.add(.app(bundleID: id, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")))
    }

    private static func title(_ trigger: PresetRule.Trigger) -> LocalizedStringKey {
        switch trigger {
        case .displays(_, let names): "With \(names)"
        case .app(_, let name): "While \(name) is open"
        case .battery: "On battery"
        case .adapter: "On power adapter"
        }
    }

    private static func symbol(_ trigger: PresetRule.Trigger) -> String {
        switch trigger {
        case .displays: "display.2"
        case .app: "app"
        case .battery: "battery.75percent"
        case .adapter: "powerplug"
        }
    }

    private func footer(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
