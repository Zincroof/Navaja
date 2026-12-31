import SwiftUI

/// Settings > Menu Bar.
struct AdvancedMenuBarTab: View {
    @ObservedObject private var stats = MenuBarStatsService.shared
    @ObservedObject private var hiding = MenuBarHideService.shared
    @ObservedObject private var spacing = MenuBarSpacingService.shared
    @ObservedObject private var quickToggles = QuickTogglesService.shared
    @ObservedObject private var appearance = CoreBrightnessService.shared
    @State private var confirmingEmptyTrash = false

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
            if hiding.isSupported {
                hidingSection
                if !hiding.hidden.isEmpty { rulesSection }
            }
            spacingSection
            quickTogglesSection
        }
        .formStyle(.grouped)
        .onAppear {
            quickToggles.refresh()
            appearance.refresh()
            spacing.refresh()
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
            Toggle("Low Power Mode", isOn: Binding(
                get: { quickToggles.lowPowerModeEnabled },
                set: { quickToggles.setLowPowerMode($0) }
            ))
            Button("Empty Trash...", role: .destructive) {
                confirmingEmptyTrash = true
            }
            .confirmationDialog("Permanently delete the items in the Trash?", isPresented: $confirmingEmptyTrash) {
                Button("Empty Trash", role: .destructive) { quickToggles.emptyTrash() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This can't be undone.")
            }
            Button("Show Paired Headphones") {
                quickToggles.refreshBluetoothDevices()
            }
            ForEach(quickToggles.bluetoothDevices) { device in
                HStack {
                    VStack(alignment: .leading) {
                        Text(verbatim: device.name)
                        Text(device.isConnected ? "Connected" : "Not Connected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(device.isConnected ? "Disconnect" : "Connect") {
                        quickToggles.toggleBluetoothDevice(id: device.id)
                    }
                }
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
                if AXIsProcessTrusted() {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Allow Accessibility in the menu bar panel to list your icons.").foregroundStyle(.secondary)
                }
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
        } header: {
            Text("Icons")
        } footer: {
            footer("Turn one off to hide it. Hidden icons come back while the pointer is at the clock, and when Navaja quits.")
        }
    }

    private var rulesSection: some View {
        Section {
            Toggle(isOn: $hiding.usesSecondaryBar) {
                Text("Show Hidden Icons in a Second Bar")
                Text("Drops a collapsible bar below the menu bar instead of expanding the top bar")
            }
            if hiding.usesSecondaryBar && !hiding.hidden.isEmpty {
                Button(hiding.isSecondaryBarOpen ? "Hide Second Bar" : "Show Second Bar") {
                    if hiding.isSecondaryBarOpen {
                        hiding.hideSecondaryBar()
                    } else {
                        hiding.showSecondaryBar(byHand: true)
                    }
                }
            }
            Toggle("While the Pointer Is in the Menu Bar", isOn: $hiding.showsOnHover)
            Toggle("While a Monitor Is Connected", isOn: $hiding.rules.withExternalDisplay)
            if hiding.hidden["system:0"] != nil {
                Toggle(isOn: $hiding.rules.batteryWhenLow) {
                    Text("Battery When Low")
                    Text("Only the battery icon, at 20% or less")
                }
            }
            AppList(title: "While Using These Apps", apps: $hiding.rules.apps)
            ActionShortcutRow(label: "Show or Hide Them Now", action: .toggleHiddenIcons)
        } header: {
            Text("Show Hidden Icons")
        }
    }

    private var spacingSection: some View {
        Section {
            Picker("Space Between Icons", selection: Binding(get: { spacing.current }, set: { spacing.set($0) })) {
                Text("Standard").tag(MenuBarSpacing.standard)
                Text("Small").tag(MenuBarSpacing.small)
                Text("Smaller").tag(MenuBarSpacing.smaller)
                Text("Smallest").tag(MenuBarSpacing.smallest)
            }
            if spacing.hasChanged {
                Label("Each app changes the next time it opens. Log out and in to change all of them.", systemImage: "info.circle").foregroundStyle(.secondary)
            }
        } header: {
            Text("Spacing")
        } footer: {
            footer("Less space fits more icons, which helps beside a notch. It stays when Navaja quits. Choose Standard to go back.")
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
        case .download: "Download Speed"
        case .upload: "Upload Speed"
        case .charging: "Charging Watts"
        case .battery: "Battery Use"
        case .worldClock: "World Clock"
        }
    }
}
