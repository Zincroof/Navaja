import SwiftUI

/// Settings > Menu Bar.
struct AdvancedMenuBarTab: View {
    @ObservedObject private var stats = MenuBarStatsService.shared
    @ObservedObject private var hiding = MenuBarHideService.shared
    @ObservedObject private var mic = MicMuteService.shared
    @ObservedObject private var quickToggles = QuickTogglesService.shared
    @ObservedObject private var audioGuard = AudioGuardService.shared
    @ObservedObject private var clipboard = ClipboardHistoryService.shared
    @ObservedObject private var colorDropper = ColorDropperService.shared
    @ObservedObject private var pixelRuler = PixelRulerService.shared
    @ObservedObject private var appearance = CoreBrightnessService.shared
    @State private var showingClipboard = false
    @State private var clipboardQuery = ""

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
                footer("Read every three seconds while something is on. Charging watts appear only while a charger is connected. Beside a notch, macOS hides icons that do not fit. Right-click or tap the icon with two fingers for the full system view.")
            }
            if hiding.isSupported { hidingSection }
            quickTogglesSection
            creatorSection
        }
        .formStyle(.grouped)
        .onAppear {
            mic.refresh()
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
            if mic.isSupported {
                Toggle("Mute Microphone", isOn: Binding(
                    get: { mic.isMuted },
                    set: { _ in mic.toggle() }
                ))
                ActionShortcutRow(label: "Mic Mute Shortcut", action: .toggleMicMute)
            } else {
                Text("No muteable microphone detected.")
                    .foregroundStyle(.secondary)
            }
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
            Toggle("Mute Speakers When Headphones Unplug", isOn: $audioGuard.isEnabled)
            Toggle("Private Clipboard History", isOn: $clipboard.isEnabled)
            if clipboard.isEnabled {
                HStack {
                    Button("View History (\(clipboard.entries.count))") {
                        showingClipboard.toggle()
                    }
                    .popover(isPresented: $showingClipboard) {
                        clipboardPopover
                    }
                    Spacer()
                    Button("Clear") {
                        clipboard.clear()
                    }
                    .disabled(clipboard.entries.isEmpty)
                }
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
            footer("On-demand switches with zero background cost and no extra permissions. Headphone Guard listens only while turned on. Clipboard History stays 100% in memory on your Mac and skips password managers. Desktop Icons and Hidden Files briefly relaunch Finder to apply.")
        }
    }

    private var creatorSection: some View {
        Section {
            HStack {
                Button(colorDropper.isSampling ? "Picking…" : "Pick Color From Screen") {
                    colorDropper.pickColor()
                }
                .disabled(colorDropper.isSampling)
                Spacer()
                Picker("Copy As", selection: $colorDropper.format) {
                    ForEach(ColorDropperService.OutputFormat.allCases) { fmt in
                        Text(fmt.rawValue).tag(fmt)
                    }
                }
                .labelsHidden()
                .frame(width: 96)
            }
            ActionShortcutRow(label: "Color Dropper Shortcut", action: .pickColor)
            HStack {
                Button(pixelRuler.isActive ? "Close Pixel Ruler" : "Measure With Pixel Ruler") {
                    pixelRuler.toggle()
                }
                Spacer()
                if let last = pixelRuler.lastMeasurement {
                    Text(verbatim: last)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            ActionShortcutRow(label: "Pixel Ruler Shortcut", action: .measurePixels)
            if !colorDropper.recent.isEmpty {
                HStack(spacing: 8) {
                    ForEach(colorDropper.recent) { swatch in
                        Button {
                            colorDropper.copy(swatch)
                        } label: {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(red: swatch.red, green: swatch.green, blue: swatch.blue))
                                .frame(width: 22, height: 22)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.secondary.opacity(0.3)))
                        }
                        .buttonStyle(.plain)
                        .help(swatch.value(for: colorDropper.format))
                    }
                    Spacer()
                    Button("Clear") { colorDropper.clear() }
                        .controlSize(.small)
                }
            }
        } header: {
            Text("Design & Color")
        } footer: {
            footer("Uses macOS's built-in color sampler — zero background cost and no Screen Recording permission needed. Click any swatch to copy it again.")
        }
    }

    private var clipboardPopover: some View {
        let filtered = clipboardQuery.isEmpty
            ? clipboard.entries
            : clipboard.entries.filter { $0.text.localizedCaseInsensitiveContains(clipboardQuery) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Clipboard History")
                    .font(.headline)
                Spacer()
                Button("Clear All") { clipboard.clear() }
                    .controlSize(.small)
                    .disabled(clipboard.entries.isEmpty)
            }
            TextField("Filter copied text…", text: $clipboardQuery)
                .textFieldStyle(.roundedBorder)
            if filtered.isEmpty {
                Text(clipboard.entries.isEmpty ? "Nothing copied yet." : "No matches.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(filtered) { entry in
                            Button {
                                clipboard.copy(entry)
                                showingClipboard = false
                            } label: {
                                Text(verbatim: entry.text)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
            Text("Stored only in memory on this Mac. Never written to disk or sent anywhere.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 340)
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
            footer("Turn one off to hide it. Hidden icons always return while the pointer is at the clock, because macOS keeps Notification Center closed otherwise, and all of them when this app quits.")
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
