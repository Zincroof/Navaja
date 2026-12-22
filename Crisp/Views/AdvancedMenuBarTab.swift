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
    @State private var clipboardPicker = ClipboardPicker(usesKeys: false)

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
                Text("No microphone found that can be muted.")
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
            Toggle("Mute Speakers When Headphones Disconnect", isOn: $audioGuard.isEnabled)
            Toggle("Clipboard History", isOn: $clipboard.isEnabled)
            if clipboard.isEnabled {
                HStack {
                    Button("View History (\(clipboard.entries.count))") {
                        showingClipboard.toggle()
                    }
                    .popover(isPresented: $showingClipboard) {
                        ClipboardHistoryView(picker: clipboardPicker)
                            .onAppear {
                                clipboardPicker.query = ""
                                clipboardPicker.choose = { showingClipboard = false }
                            }
                    }
                    Spacer()
                    Button("Clear") {
                        clipboard.clear()
                    }
                    .disabled(!clipboard.hasUnpinned)
                }
                ActionShortcutRow(label: "Clipboard History Shortcut", action: .showClipboardHistory)
                Picker("Clear Automatically", selection: $clipboard.clearAfter) {
                    Text("Never").tag(0)
                    Text("After 1 Hour").tag(60)
                    Text("After 8 Hours").tag(480)
                    Text("After 1 Day").tag(1440)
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
            footer("Clipboard history keeps text, pictures and files you copy. It is never saved to disk and skips password managers. Pinned items are not cleared automatically. The shortcut opens it over any app and pastes what you choose. Finder restarts when you change desktop icons or hidden files.")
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
            footer("Click a color to copy it again.")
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
