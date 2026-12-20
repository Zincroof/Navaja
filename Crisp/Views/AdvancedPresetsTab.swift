import SwiftUI
import UniformTypeIdentifiers

/// Settings > Presets & Layout.
struct AdvancedPresetsTab: View {
    @ObservedObject private var rules = PresetRuleService.shared
    @ObservedObject private var presets = PresetService.shared
    @ObservedObject private var layout = LayoutGuardService.shared

    var body: some View {
        Form {
            Section {
                if presets.presets.isEmpty {
                    Text("Save a preset in the menu bar panel first, such as one with HDR on.").foregroundStyle(.secondary)
                }
                ForEach(rules.rules) { rule in
                    HStack {
                        Label { Text(Self.title(rule.trigger)) } icon: { Image(systemName: Self.symbol(rule.trigger)) }
                        Spacer()
                        Picker("Preset", selection: Binding(get: { rule.presetID }, set: { rules.setPreset($0, of: rule) })) {
                            if !presets.presets.contains(where: { $0.id == rule.presetID }) { Text("Deleted").tag(rule.presetID) }
                            ForEach(presets.presets) { Text(verbatim: $0.name).tag($0.id) }
                        }
                        .labelsHidden().fixedSize()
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
                .disabled(presets.presets.isEmpty)
            } header: {
                Text("Automatic Presets")
            } footer: {
                footer("A rule applies its preset when it starts to be true. When an app's rule ends, the displays go back to how they were, so HDR can be on only while a video app is open.")
            }
            Section {
                CenteredToggle(title: "Keep My Display Arrangement",
                               detail: Text("Puts displays back if macOS moves them after a reconnect or sleep"), isOn: $layout.isEnabled)
            } header: {
                Text("Layout")
            } footer: {
                footer("Remembers places and resolutions for each set of displays. Arrange them as usual; what you change while they stay connected becomes the new arrangement.")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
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
