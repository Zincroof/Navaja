import SwiftUI

/// Settings > Menu Bar.
struct AdvancedMenuBarTab: View {
    @ObservedObject private var stats = MenuBarStatsService.shared
    @ObservedObject private var hiding = MenuBarHideService.shared
    @ObservedObject private var quickToggles = QuickTogglesService.shared
    @ObservedObject private var appearance = CoreBrightnessService.shared

    var body: some View {
        Form {
            Section {
                ForEach(MenuBarStat.allCases.filter { !$0.needsBattery || stats.hasBattery }, id: \.self) { stat in
                    Toggle(Self.title(stat), isOn: Binding(
                        get: { stats.shown.contains(stat) }, set: { stats.set(stat, shown: $0) }))
                }
                if stats.shown.contains(.worldClock) {
                    Picker("Second Time Zone", selection: $stats.worldClockZoneID) {
                        ForEach(MenuBarStatsService.worldClockZones, id: \.id) { zone in
                            Text("\(zone.name) (\(zone.code))").tag(zone.id)
                        }
                    }
                }
            } header: {
                Text("Show Beside the Icon")
            } footer: {
                footer("Right-click the icon to see everything. Charging watts show only while a charger is connected. If something is missing, there may be no room beside the notch.")
            }
            if hiding.isSupported { hidingSection }
            quickTogglesSection
        }
        .formStyle(.grouped)
        .onAppear {
            quickToggles.refresh()
            appearance.refresh()
        }
        .task {
            while !Task.isCancelled {
                await hiding.refresh()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
        .scrollDisabled(true)  // the window's scroll view scrolls
    }

    private var quickTogglesSection: some View {
        Section {
            if appearance.darkModeAvailable {
                Toggle("Dark Mode", isOn: Binding(get: { appearance.darkModeEnabled }, set: { appearance.setDarkMode($0) }))
            }
            Toggle("Show Desktop Icons", isOn: Binding(
                get: { quickToggles.desktopIconsVisible },
                set: { quickToggles.setDesktopIcons(visible: $0) }
            ))
            Toggle("Show Hidden Files in Finder", isOn: Binding(
                get: { quickToggles.hiddenFilesVisible },
                set: { quickToggles.setHiddenFiles(visible: $0) }
            ))
            Toggle("Screen-Share Safe", isOn: Binding(
                get: { quickToggles.screenShareSafe },
                set: { _ in quickToggles.toggleScreenShareSafe() }
            ))
            if quickToggles.screenShareSafe {
                ActionShortcutRow(label: "Screen-Share Shortcut", action: .toggleScreenShareSafe)
            }
            Button("Sleep Display Now") {
                quickToggles.sleepDisplay()
            }
            Button("Eject All External Drives") {
                quickToggles.ejectDrives()
            }
        } header: {
            Text("Quick Toggles")
        } footer: {
            footer("Finder restarts when you change desktop icons or hidden files.")
        }
    }

    private var hidingSection: some View {
        Section {
            if hiding.wasRefused {
                Text("macOS did not allow hiding icons.").foregroundStyle(.orange)
            }
            if hiding.icons.isEmpty {
                Text("Allow Accessibility in the menu bar panel to list your icons.").foregroundStyle(.secondary)
            }
            ForEach(hiding.icons) { icon in
                Toggle(isOn: Binding(get: { hiding.hidden[icon.id] == nil }, set: { hiding.set(icon, hidden: !$0) })) {
                    Label {
                        Text(verbatim: icon.name)
                    } icon: {
                        if let path = icon.path {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18)
                        } else {
                            Image(systemName: icon.symbol ?? "app.dashed").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !hiding.hidden.isEmpty {
                Toggle("Show Hidden Icons While the Pointer Is in the Menu Bar", isOn: $hiding.showsOnHover)
            }
        } header: {
            Text("Icons")
        } footer: {
            footer("Turn one off to hide it. Hidden icons come back while the pointer is at the clock, and when Navaja quits.")
        }
    }

    private func footer(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func title(_ stat: MenuBarStat) -> LocalizedStringKey {
        switch stat {
        case .processor: "Processor"
        case .memory: "Memory"
        case .temperature: "Chip Temperature"
        case .graphics: "Graphics"
        case .fan: "Fan Speed"
        case .disk: "Disk Used"
        case .download: "Download"
        case .upload: "Upload"
        case .charging: "Charging Watts"
        case .battery: "Battery Use"
        case .worldClock: "World Clock"
        }
    }
}
