import SwiftUI

/// Settings > Windows: focus dimming, window shortcuts, zones and remembered positions.
struct AdvancedWindowsTab: View {
    @ObservedObject private var focus = FocusDimService.shared
    @ObservedObject private var windows = WindowService.shared
    @State private var trusted = AXIsProcessTrusted()
    @State private var tilesInMacOS = WindowService.macOSTilesAtEdges

    var body: some View {
        Form {
            if !trusted {
                Section {
                    CenteredRow(title: "Accessibility Is Off", detail: Text("Needed to move windows of other apps")) {
                        Button("Open System Settings") { BrightnessKeyService.openSettings() }
                    }
                }
            }
            Section("Focus") {
                CenteredToggle(title: "Dim Everything Behind the Front Window",
                               detail: Text("Your current window stays bright"), isOn: $focus.isEnabled)
                if focus.isEnabled {
                    LabeledContent("Amount") {
                        HStack(spacing: 8) {
                            Slider(value: $focus.strength, in: 0.1...0.9).accessibilityLabel("Amount")
                            Text(focus.strength, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit().frame(width: 40, alignment: .trailing)
                        }
                    }
                    Toggle("Dim Other Displays Too", isOn: $focus.otherDisplays)
                }
                ActionShortcutRow(label: "Turn Focus On or Off", action: .toggleFocusDim)
            }
            Section {
                CenteredToggle(title: "Snap to Zones", detail: Text("Hold Shift while dragging a window to see the zones"),
                               isOn: $windows.zonesEnabled)
                if windows.zonesEnabled {
                    HStack(spacing: 10) {
                        ForEach(ZoneLayout.allCases, id: \.self) { layout in
                            ZoneLayoutButton(layout: layout, selected: windows.layout == layout) { windows.layout = layout }
                        }
                    }
                    .padding(.vertical, 4)
                }
                CenteredToggle(title: "Snap at Screen Edges", detail: Text("Drag a window to a side for half, a corner for a quarter, the top to fill, or the bottom for a third"),
                               isOn: $windows.snapsAtEdges)
                if windows.snapsAtEdges, tilesInMacOS {
                    HStack {
                        Label("macOS also does this. Turn off tiling at the edges in Desktop & Dock.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Open Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") { NSWorkspace.shared.open(url) }
                        }
                    }
                }
                LabeledContent("Space Between Windows") {
                    HStack(spacing: 8) {
                        Slider(value: $windows.gap, in: 0...24, step: 4).accessibilityLabel("Space Between Windows")
                        Text(verbatim: "\(Int(windows.gap))").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            } header: {
                Text("Snapping")
            }
            if AXWindow.hasIDs {
                Section("Monitors") {
                    CenteredToggle(title: "Remember Window Positions",
                                   detail: Text("Puts windows back when you reconnect your monitors"),
                                   isOn: $windows.remembersPositions)
                }
            }
            ToolSection(page: .windows)
            Section {
                ActionShortcutRow(label: "Left Half", action: .windowLeftHalf)
                ActionShortcutRow(label: "Right Half", action: .windowRightHalf)
                ActionShortcutRow(label: "Top Half", action: .windowTopHalf)
                ActionShortcutRow(label: "Bottom Half", action: .windowBottomHalf)
                ActionShortcutRow(label: "Left Third", action: .windowLeftThird)
                ActionShortcutRow(label: "Center Third", action: .windowCenterThird)
                ActionShortcutRow(label: "Right Third", action: .windowRightThird)
                ActionShortcutRow(label: "Left Two Thirds", action: .windowLeftTwoThirds)
                ActionShortcutRow(label: "Right Two Thirds", action: .windowRightTwoThirds)
                ActionShortcutRow(label: "Fill Screen", action: .windowMaximize)
                ActionShortcutRow(label: "Center", action: .windowCenter)
                ActionShortcutRow(label: "Move to Next Display", action: .windowNextDisplay)
                ActionShortcutRow(label: "Put Back", action: .windowRestore)
            } header: {
                Text("Window Shortcuts")
            } footer: {
                Text("For your current window. Put Back returns it to where it was.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
        .onAppear { trusted = AXIsProcessTrusted() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AXIsProcessTrusted()
            tilesInMacOS = WindowService.macOSTilesAtEdges
        }
    }
}

struct ActionShortcutRow: View {
    let label: LocalizedStringKey
    let action: ShortcutAction
    @ObservedObject private var settings = SettingsService.shared

    var body: some View {
        ShortcutRecorderRow(label: label, shortcut: Binding(
            get: { settings.actionShortcuts[action] },
            set: { new in settings.assignStaticShortcut(new) { settings.actionShortcuts[action] = $0 } }),
            stopsOnPanelClose: false)
            .padding(.horizontal, -12)  // the row's own inset is for the panel
    }
}

private struct ZoneLayoutButton: View {
    let layout: ZoneLayout
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            GeometryReader { geo in
                ForEach(layout.zones.indices, id: \.self) { index in
                    let frame = WindowLayout.frame(layout.zones[index], in: CGRect(origin: .zero, size: geo.size), gap: 4)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
            .frame(height: 52)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(Text(name))
    }

    private var name: LocalizedStringKey {
        switch layout {
        case .halves: "Two Columns"
        case .thirds: "Three Columns"
        case .wideCenter: "Wide Center"
        case .quarters: "Four Corners"
        case .mainAndStack: "Main and Stack"
        }
    }
}
