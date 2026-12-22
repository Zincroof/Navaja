import SwiftUI

// The three tabs of the Advanced Settings window (AdvancedSettingsWindowController).
// A setting goes here when Crisp works fully without it: it fixes an unusual monitor,
// tunes a default, or serves scripts and power users (docs/DESIGN.md). A row that does
// not apply on this Mac right now is hidden.

// MARK: - General

struct AdvancedGeneralTab: View {
    @ObservedObject private var settings = SettingsService.shared
    @ObservedObject private var autoBrightness = AutoBrightnessService.shared
    @ObservedObject private var menuBarIcon = MenuBarIconVisibility.shared
    @EnvironmentObject var displayManager: DisplayManager
    @State private var cliInstalled = CrispctlInstaller.isInstalled
    @State private var tuning = false

    private var physicalDisplays: [DisplayInfo] {
        displayManager.displays.filter { !VirtualDisplayService.shared.isVirtualDisplay($0.displayID) }
    }

    /// The combined volume slider needs the volume sliders and two speakers.
    private var showsCombinedVolume: Bool {
        settings.showVolumeSliders
            && physicalDisplays.filter { !$0.isBuiltin && $0.volumeSupported }.count > 1
    }

    /// The ratio relates the built-in to the externals, so it needs both to be on.
    private var hasBuiltinAndExternal: Bool {
        physicalDisplays.contains(where: { $0.isBuiltin }) && physicalDisplays.contains(where: { !$0.isBuiltin })
    }

    /// Auto Brightness follows the built-in's own brightness, so a Mac without one has none.
    /// Still shown while on, so it can be turned off. From the display list: the service's
    /// own read exists only once tracking runs.
    private var showsAutoBrightness: Bool {
        physicalDisplays.contains(where: { $0.isBuiltin }) || autoBrightness.isEnabled
    }

    /// The slider's own value: 100% is Crisp's match from the rated nits. The effective
    /// ratio (external nits / built-in nits x this) read as a second, unrelated number.
    private var ratioPercent: Int {
        Int((settings.combinedBuiltinBrightnessFactor * 100).rounded())
    }

    var body: some View {
        let showsSwitches = PhysicalDisplayToggleService.shared.isSupported
        // No built-in panel to turn off on a Mac with no battery (a disconnected built-in
        // leaves the display list, so the battery is the laptop test), nor on Intel.
        let showsAutoDisconnect = showsSwitches && PhysicalDisplayToggleService.hasBattery
        Form {
            Section {
                Toggle("Launch at Login", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { newValue in
                        if newValue { LaunchService.shared.enable() } else { LaunchService.shared.disable() }
                        settings.launchAtLogin = LaunchService.shared.isEnabled
                    }
                ))
                if menuBarIcon.isVisible {
                    Toggle("Show in Menu Bar", isOn: $menuBarIcon.isVisible)
                } else {
                    // The friendly nudge while the icon is hidden, by this switch or by macOS.
                    CenteredToggle(title: "Show in Menu Bar",
                                   detail: Text("Shows the Navaja icon in the menu bar"),
                                   isOn: $menuBarIcon.isVisible)
                }
            }
            Section("Brightness") {
                if showsAutoBrightness {
                    CenteredToggle(title: "Auto Brightness",
                                   detail: Text("External displays use the same brightness as the built-in one"),
                                   isOn: $autoBrightness.isEnabled)
                    if autoBrightness.isEnabled {
                        CenteredToggle(title: "Keep differences",
                                       detail: Text("External displays follow the built-in one and keep the difference you set"),
                                       isOn: $autoBrightness.relativeMode)
                    }
                }
                Toggle("Show Combined Brightness", isOn: $settings.showCombinedBrightness)
                if (settings.showCombinedBrightness || autoBrightness.isEnabled) && physicalDisplays.count > 1 {
                    CenteredToggle(title: "Match real brightness",
                                   detail: Text("Uses how bright each display can get"),
                                   isOn: $settings.matchBrightnessByLuminance)
                }
                if settings.showCombinedBrightness && physicalDisplays.count > 1 {
                    CenteredRow(title: "Fine-Tune Each Display", detail: Text("Set each display until they look the same")) {
                        Button("Adjust…") { tuning = true }
                    }
                    .sheet(isPresented: $tuning) { CombinedTuningView(displays: physicalDisplays) }
                }
                if settings.matchBrightnessByLuminance
                    && (settings.showCombinedBrightness || autoBrightness.isEnabled) && hasBuiltinAndExternal {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Brightness match")
                            Spacer()
                            Text("\(ratioPercent)%").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(
                            value: $settings.combinedBuiltinBrightnessFactor,
                            in: CombinedBrightnessMath.builtinAdjustmentRange
                        )
                        .accessibilityLabel("Brightness match")
                        .accessibilityValue("\(ratioPercent)%")
                        Text("HDR monitors often claim to be brighter than they are, "
                             + "so lower this if the built-in display is too bright")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                CenteredToggle(title: "Smooth brightness changes",
                               detail: Text("External displays fade to the new brightness"),
                               isOn: $settings.smoothBrightnessChanges)
            }
            Section("Volume") {
                // Hiding the sliders does not disable the volume keys.
                Toggle("Show Volume Sliders", isOn: $settings.showVolumeSliders)
                if showsCombinedVolume {
                    Toggle("Show Combined Volume", isOn: $settings.showCombinedVolume)
                }
            }
            if showsAutoDisconnect {
                Section("Displays") {
                    CenteredToggle(title: "Auto-Disconnect Built-in",
                                   detail: Text("Turns off the built-in display when you connect an external one"),
                                   isOn: $settings.disconnectBuiltinWhenDocked)
                    .onChange(of: settings.disconnectBuiltinWhenDocked) { _, isOn in
                        if isOn {
                            PhysicalDisplayToggleService.shared.reapplyParkedIfDocked()
                        } else {
                            PhysicalDisplayToggleService.shared.clearParked()
                        }
                    }
                }
            }
            if showsSwitches {
                Section("Menu Bar") {
                    CenteredToggle(title: "Show Connection Switches",
                                   detail: Text("Adds a switch to each display to disconnect it"),
                                   isOn: $settings.showConnectionSwitches)
                }
            }
            if !KeepAwakeService.isDisabledByPolicy {
                Section("Keep Awake") {
                    CenteredToggle(title: "Show in Menu Bar",
                                   detail: Text("Click the cup to turn Keep Awake on or off, right-click it for a time limit"),
                                   isOn: $settings.showKeepAwakeInMenuBar)
                    CenteredToggle(title: "Keep Displays On",
                                   detail: Text("If off, the Mac stays awake but the displays can sleep"),
                                   isOn: $settings.keepAwakeDisplaysOn)
                    CenteredToggle(title: "Stop on Battery Power",
                                   detail: Text("Turns off Keep Awake when you unplug"),
                                   isOn: $settings.keepAwakeOnlyOnPower)
                    CenteredRow(title: "Stop Below Battery",
                                detail: Text("Turns off Keep Awake at this battery level")) {
                        Picker("Stop Below Battery", selection: $settings.keepAwakeBatteryFloor) {
                            Text("Off").tag(0)
                            ForEach([10, 15, 20, 30, 50], id: \.self) { Text(verbatim: "\($0)%").tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    .disabled(settings.keepAwakeOnlyOnPower)
                }
            }
            Section("Quick Fixes") {
                CenteredRow(title: "Reset Menu Bar",
                            detail: Text("Fixes a stuck or gray menu bar")) {
                    Button("Reset") { Self.restartProcess("MenuBarAgent") }
                }
                CenteredRow(title: "Restart Dock",
                            detail: Text("Fixes a stuck Dock, Spaces or Mission Control")) {
                    Button("Restart") { Self.restartProcess("Dock") }
                }
            }
            Section {
                CenteredRow(title: "Save Settings", detail: Text("Saves all your settings and presets in one file")) {
                    Button("Save…") { SettingsBackupService.save() }
                }
                CenteredRow(title: "Load Settings", detail: Text("Replaces your settings with the ones in a file")) {
                    HStack(spacing: 8) {
                        if SettingsBackupService.canUndo { Button("Undo Last Load…") { SettingsBackupService.undo() } }
                        Button("Load…") { SettingsBackupService.load() }
                    }
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("The file can include your Day & Night location and saved text. Launch at Login and Family & Kid Mode are not included.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            if CrispctlInstaller.isAvailable {
                Section("Automation") {
                    CenteredToggle(title: "Command Line Tool", detail: Text("Lets you use crispctl in Terminal"), isOn: Binding(
                        get: { cliInstalled },
                        set: { newValue in
                            Task {
                                if newValue { await CrispctlInstaller.install() } else { await CrispctlInstaller.uninstall() }
                                cliInstalled = CrispctlInstaller.isInstalled
                            }
                        }
                    ))
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls; this one took the wheel
        .onAppear {
            cliInstalled = CrispctlInstaller.isInstalled
            settings.launchAtLogin = LaunchService.shared.isEnabled  // may change in System Settings
        }
        .frame(maxWidth: .infinity)  // the window sets the width, scroll bar included
    }

    private static func restartProcess(_ name: String) {
        guard name == "MenuBarAgent" || name == "Dock" else { return }
        Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            process.arguments = name == "MenuBarAgent" ? ["-KILL", name] : [name]
            try? process.run()
            process.waitUntilExit()
        }
    }
}

// MARK: - Keyboard

/// The curated global-shortcut actions (issues #61, #160, #23). Per-preset shortcuts
/// live on the presets in the panel, not here.
struct AdvancedKeyboardTab: View {
    @ObservedObject private var settings = SettingsService.shared
    @EnvironmentObject var displayManager: DisplayManager
    // Until the keys can work the section asks for access (the panel asks too, so people
    // who never open this window are asked); then it picks which displays the keys adjust.
    // The access is not observable, so it is re-read when Crisp becomes active.
    @State private var keyAccess = BrightnessKeyService.shared.access
    /// The switch was turned on in this window: on macOS 27.3 the steps show under it.
    @State private var requesting = BrightnessKeyService.shared.asked

    private var splitPermissions: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    /// Externals with speaker volume, which the volume keys can drive.
    private var volumeDisplays: [DisplayInfo] {
        displayManager.displays.filter { !$0.isBuiltin && $0.volumeSupported }
    }

    var body: some View {
        Form {
            Section {
                if keyAccess == .full {
                    Picker("Brightness Keys", selection: $settings.brightnessKeyTarget) {
                        ForEach(BrightnessKeyTarget.allCases, id: \.self) { Text(targetName($0)).tag($0) }
                    }
                    // Keyed by displayUUID so the choice survives reconnects.
                    if settings.brightnessKeyTarget == .selected {
                        ForEach(displayManager.displays) { display in
                            Toggle(display.name, isOn: Binding(
                                get: { settings.brightnessKeySelectedDisplayUUIDs.contains(display.displayUUID) },
                                set: { isOn in
                                    if isOn {
                                        settings.brightnessKeySelectedDisplayUUIDs.insert(display.displayUUID)
                                    } else {
                                        settings.brightnessKeySelectedDisplayUUIDs.remove(display.displayUUID)
                                    }
                                }
                            ))
                        }
                    }
                    Picker("Brightness Key Steps", selection: $settings.brightnessKeyStops) {
                        Text("Standard (16)").tag(16)
                        Text("Fine (32)").tag(32)
                        Text("Finest (64)").tag(64)
                    }
                    CenteredToggle(title: "One Brightness Slider",
                                   detail: Text("One slider from extra dim to extra bright, instead of the macOS one"),
                                   isOn: $settings.ownBrightnessSlider)
                    Picker("Volume Keys", selection: $settings.volumeKeyTarget) {
                        Text("Follow the audio output").tag(VolumeKeyTarget.audioOutput)
                        Text("Selected displays only").tag(VolumeKeyTarget.selected)
                    }
                    if settings.volumeKeyTarget == .selected {
                        ForEach(volumeDisplays) { display in
                            Toggle(display.name, isOn: Binding(
                                get: { settings.volumeKeySelectedDisplayUUIDs.contains(display.displayUUID) },
                                set: { isOn in
                                    if isOn {
                                        settings.volumeKeySelectedDisplayUUIDs.insert(display.displayUUID)
                                    } else {
                                        settings.volumeKeySelectedDisplayUUIDs.remove(display.displayUUID)
                                    }
                                }
                            ))
                        }
                    }
                } else if keyAccess == .limited {
                    // macOS 27.3 "Choose Apps": the tap is made but hears nothing (#365).
                    CenteredRow(
                        title: "Brightness and volume keys",
                        // swiftlint:disable:next line_length - localized literal, splitting would change its catalog key
                        detail: Text("Navaja was added the wrong way. In System & App Protection Override, remove it with −, then add it with Override System Protections, not Choose Apps.")
                            .foregroundColor(.orange)
                    ) {
                        Button("Open System Settings") { BrightnessKeyService.openSettings() }
                    }
                } else {
                    // Also in the panel, which is where most people meet it.
                    CenteredToggle(
                        title: "Brightness and volume keys",
                        detail: splitPermissions
                            ? Text("Lets the keys control external displays. Allow it once in System & App Protection Override.")
                            : Text("Lets the keys control external displays. Allow Accessibility once."),
                        isOn: Binding(
                            get: { splitPermissions && (requesting || keyAccess == .pending) },
                            set: { on in
                                requesting = on
                                if on {
                                    BrightnessKeyService.requestAccess()
                                } else {
                                    BrightnessKeyService.shared.asked = false
                                }
                            }
                        )
                    )
                    if splitPermissions && (requesting || keyAccess == .pending) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("To finish in System Settings:")
                            Text("1. Click +, then choose Navaja under Recently Requested.")
                            Text("2. Click Override System Protections, then OK on each row.")
                            Text("Choose Apps does not work for the keys.")
                                .foregroundStyle(.secondary)
                            Button("Open System Settings") { BrightnessKeyService.openSettings() }
                                .padding(.top, 2)
                        }
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if keyAccess == .full, KeyboardLightService.shared.isAvailable || ExternalKeyboardLightService.shared.isActive {
                Section("Keyboard Brightness") {
                    CenteredToggle(title: "Use ⌥ with the Brightness Keys",
                                   detail: Text("Hold ⌥ and press a brightness key to change the keyboard light"),
                                   isOn: $settings.optionKeysAdjustKeyboard)
                }
            }
            ExtraDimSettingsSection()
            ExternalKeyboardSettingsSection()
            KeyTweakSections()
            Section("Keyboard Shortcuts") {
                recorder("Toggle HiDPI", \.hidpiShortcut) { settings.hidpiShortcut = $0 }
                caption("Switches the display under the pointer between HiDPI and low resolution.")
                recorder("Brightness Up", \.brightnessUpShortcut) { settings.brightnessUpShortcut = $0 }
                recorder("Brightness Down", \.brightnessDownShortcut) { settings.brightnessDownShortcut = $0 }
                caption("For keyboards without brightness keys")
                recorder("Volume Up", \.volumeUpShortcut) { settings.volumeUpShortcut = $0 }
                recorder("Volume Down", \.volumeDownShortcut) { settings.volumeDownShortcut = $0 }
                recorder("Mute", \.muteShortcut) { settings.muteShortcut = $0 }
                caption("For keyboards without volume keys. Needs the same permission as the brightness keys.")
                if KeyboardLightService.shared.isAvailable {
                    actionRecorder("Keyboard Light Up", .keyboardLightUp)
                    actionRecorder("Keyboard Light Down", .keyboardLightDown)
                }
                actionRecorder("Toggle Extra Dim", .toggleExtraDim)
                actionRecorder("Toggle Extra Brightness", .toggleExtraBrightness)
                caption("For the display your pointer is on")
                actionRecorder("Toggle Menu Bar in Full Screen", .toggleFullScreenMenuBar)
                actionRecorder("Next Favorite Resolution", .nextFavoriteResolution)
                caption("Switches the display your pointer is on between your starred resolutions")
                if PhysicalDisplayToggleService.shared.isSupported {
                    actionRecorder("Disconnect Display Under Pointer", .disconnectDisplay)
                    actionRecorder("Reconnect All Displays", .reconnectDisplays)
                    caption("Your last display always stays on. Quitting Navaja brings the others back.")
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls; this one took the wheel
        .onAppear {
            keyAccess = BrightnessKeyService.shared.access
            requesting = BrightnessKeyService.shared.asked
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            keyAccess = BrightnessKeyService.shared.access
            requesting = BrightnessKeyService.shared.asked
        }
        .frame(maxWidth: .infinity)  // the window sets the width, scroll bar included
    }

    private func targetName(_ target: BrightnessKeyTarget) -> String {
        switch target {
        case .underCursor: return String(localized: "Follow the pointer")
        case .allDisplays: return String(localized: "All connected displays")
        case .selected:    return String(localized: "Selected displays only")
        }
    }

    /// Commits at once (no form to save): store, take the combo off whatever else held
    /// it, re-register.
    private func recorder(_ label: String, _ path: KeyPath<SettingsService, KeyboardShortcut?>,
                          assign: @escaping (KeyboardShortcut?) -> Void) -> some View {
        ShortcutRecorderRow(
            label: label,
            shortcut: Binding(
                get: { settings[keyPath: path] },
                set: { newValue in settings.assignStaticShortcut(newValue, assign: assign) }
            ),
            stopsOnPanelClose: false
        )
        .padding(.horizontal, -12)  // the row's own inset is for the panel
    }

    private func actionRecorder(_ label: String, _ action: ShortcutAction) -> some View {
        ActionShortcutRow(label: label, action: action)
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Displays

/// The connected displays as pictures in a row, left to right as they are arranged (as
/// System Settings > Displays shows them), and the selected one's settings below. The row
/// scrolls sideways when the displays do not fit, so every name and shape stays whole.
/// Virtual displays have their own tab.
struct AdvancedDisplaysTab: View {
    @EnvironmentObject var displayManager: DisplayManager
    @State private var selection: CGDirectDisplayID?
    @State private var arranging = false

    var body: some View {
        let displays = advancedSettingsDisplays(displayManager.displays).sorted {
            ($0.bounds.minX, $0.bounds.minY) < ($1.bounds.minX, $1.bounds.minY)
        }
        let selected = displays.first(where: { $0.displayID == selection }) ?? displays.first
        VStack(spacing: 0) {
            let pictures = HStack(alignment: .bottom, spacing: 20) {
                ForEach(displays) { display in
                    DisplayPicture(display: display, isSelected: display.displayID == selected?.displayID)
                        .onTapGesture { selection = display.displayID }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            let showsArrange = displayManager.displays.count > 1
            ZStack(alignment: .bottomLeading) {
                // Centred on the whole width while the row fits, scrolled when it does not.
                // The same inset on both sides keeps the pictures clear of the button.
                // ponytail: fixed inset for the button's width; measure it if a translation outgrows it.
                ViewThatFits(in: .horizontal) {
                    pictures.frame(maxWidth: .infinity)
                    ScrollView(.horizontal) { pictures }
                }
                .padding(.horizontal, showsArrange ? 100 : 0)
                // Outside the scrolling row, so it stays in reach with many displays.
                if showsArrange {
                    Button("Arrange…") { arranging = true }
                        .padding(.leading, 20)
                        .padding(.bottom, 18)
                }
            }
            .zIndex(1)  // the notch draws over the divider
            Divider()
            if let selected {
                AdvancedDisplayPage(display: selected, displayManager: displayManager)
                    .id(selected.displayID)  // fresh controllers per display
            }
        }
        .frame(maxWidth: .infinity)  // the window sets the width, scroll bar included
        // The panel's arranger (Tools > Arrange Displays) in a sheet, as System Settings has.
        .sheet(isPresented: $arranging) {
            VStack(alignment: .trailing, spacing: 12) {
                ArrangementView()
                    .environmentObject(displayManager)
                    .frame(width: 460)
                Button("Done") { arranging = false }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
    }
}

/// One display in the row: its wallpaper in the display's shape, sized by its physical
/// diagonal so a 49-inch display reads larger than a 24-inch one, and its full name.
private struct DisplayPicture: View {
    @ObservedObject var display: DisplayInfo
    let isSelected: Bool
    @State private var wallpaper: NSImage?

    private var size: CGSize {
        let aspect = display.bounds.height > 0 ? display.bounds.width / display.bounds.height : 16.0 / 9
        let millimetres = CGDisplayScreenSize(display.displayID)
        let diagonal = hypot(millimetres.width, millimetres.height)
        // ponytail: 0.2 pt per mm puts a 27-inch 16:9 at about 120 pt wide, as System Settings
        // draws it; a laptop reads as at least 20 inch so it is not tiny; no EDID size reads as 27 inch.
        let points = min(max(diagonal > 0 ? diagonal : 686, 500), 1300) * 0.2
        let height = points / (1 + aspect * aspect).squareRoot()
        return CGSize(width: height * aspect, height: height)
    }

    var body: some View {
        VStack(spacing: 6) {
            // A black bezel, and a base under the built-in, as System Settings draws them.
            VStack(spacing: 0) {
                Group {
                    if let wallpaper {
                        Image(nsImage: wallpaper).resizable().scaledToFill()
                    } else {
                        Color(nsColor: .controlBackgroundColor)
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .padding(display.isBuiltin ? 3 : 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(.black))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.gray.opacity(0.5), lineWidth: 1))
                if display.isBuiltin {
                    UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3)
                        .fill(Color(white: 0.6))
                        .frame(width: size.width + 22, height: 4)
                }
            }
            Text(display.name)
                .font(.callout.weight(.semibold))
                .fixedSize()
        }
        // The selected display points at its settings with a notch in the line below the
        // row, as in System Settings. The row's bottom padding is 16.
        .overlay(alignment: .bottom) {
            if isSelected {
                SelectionNotch().fill(Color(nsColor: .windowBackgroundColor))
                    .overlay(SelectionNotch().stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                    .frame(width: 18, height: 9)
                    .offset(y: 16.5)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(display.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .task(id: display.displayID) { wallpaper = await DesktopWallpaper.image(for: display.displayID) }
    }
}

/// An open-bottomed triangle: the notch under the selected display picture.
private struct SelectionNotch: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

/// The displays the Displays tab lists (every one but Crisp's virtual displays); also
/// decides whether the tab is shown.
@MainActor
func advancedSettingsDisplays(_ displays: [DisplayInfo]) -> [DisplayInfo] {
    displays.filter { !VirtualDisplayService.shared.isVirtualDisplay($0.displayID) }
}

/// The settings of one display, grouped by topic as System Settings > Displays groups
/// them. The card in the panel repeats the ones changed often; a row only in this window
/// sits in its topic's section like any other (Volume Control). Panel only: applying a
/// preset, the volume slider, and settings that belong with a panel control (Smooth
/// Scaling with the resolution slider, Image Adjustment).
private struct AdvancedDisplayPage: View {
    @ObservedObject var display: DisplayInfo
    @EnvironmentObject var displayManager: DisplayManager
    @StateObject private var modes: DisplayModeController
    @StateObject private var color: DisplayProfileController
    @StateObject private var rotation: RotationController
    @ObservedObject private var favorites = FavoriteResolutions.shared
    @ObservedObject private var pictures = PictureInPictureService.shared
    @AppStorage(BrightnessBoostService.pausesInLowPowerKey) private var boostPausesInLowPower = false
    @AppStorage(BrightnessBoostService.easesOffEarlyKey) private var boostEasesOffEarly = false
    @State private var profiles: [ICCProfile] = []
    @State private var profilePath: URL?
    @State private var errorText: String?
    @State private var busy = false
    /// Bumped on every display reconfiguration, which an HDR flip fires: macOS offers
    /// "Automatically adjust brightness" on an HDR external only while HDR is on.
    @State private var screenChanges = 0

    init(display: DisplayInfo, displayManager: DisplayManager) {
        self.display = display
        _modes = StateObject(wrappedValue: DisplayModeController(display: display, displayManager: displayManager))
        _color = StateObject(wrappedValue: DisplayProfileController(display: display))
        _rotation = StateObject(wrappedValue: RotationController(display: display, displayManager: displayManager))
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 6) {
                    resolutionPicker
                    if let group = modes.currentGroup {
                        let isFavorite = favorites.ids(for: display).contains(group.id)
                        Button { favorites.toggle(group, for: display) } label: { Image(systemName: isFavorite ? "star.fill" : "star") }
                            .buttonStyle(.borderless)
                            .help(isFavorite ? "Remove from Favorites" : "Add to Favorites")
                            .accessibilityLabel(isFavorite ? "Remove from Favorites" : "Add to Favorites")
                    }
                }
                if let group = modes.currentGroup, group.hasMultipleRates {
                    Picker("Refresh Rate", selection: Binding(
                        get: { modes.currentMode?.id ?? 0 },
                        set: { id in if let mode = group.modes.first(where: { $0.id == id }) { modes.selectRefresh(mode) } }
                    )) {
                        ForEach(group.modes) { Text(verbatim: modes.refreshLabel($0)).tag($0.id) }
                    }
                }
                if rotation.isAvailable {
                    Picker("Rotation", selection: Binding(get: { rotation.current }, set: { rotation.select($0) })) {
                        ForEach(DisplayRotation.allCases) { Text(verbatim: $0.label).tag($0) }
                    }
                    .disabled(rotation.pending != nil)
                }
                NotchView(display: display, inForm: true)
                if let message = modes.errorMessage ?? rotation.errorMessage ?? errorText {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Color") {
                if !color.presetName.isEmpty {
                    Picker("Preset", selection: Binding(
                        get: { color.activePresetIndex ?? -1 },
                        set: { index in
                            if DisplayPresetService.shared.setActivePreset(index: index, for: display.displayID) {
                                color.reload()
                            }
                        }
                    )) {
                        ForEach(color.presets, id: \.index) { Text(verbatim: $0.name).tag($0.index) }
                    }
                } else {
                    Picker("Color Profile", selection: Binding(
                        get: { profilePath },
                        set: { path in
                            guard let profile = profiles.first(where: { $0.path == path }) else { return }
                            if ColorProfileService.shared.setProfile(profile, for: display.displayID) {
                                profilePath = path
                            } else {
                                showError(String(localized: "That did not work. Try again."))
                            }
                        }
                    )) {
                        ForEach(profiles, id: \.path) { Text(verbatim: $0.name).tag(Optional($0.path)) }
                    }
                    .task { await loadProfiles() }
                }
                if !display.isBuiltin {
                    AdvancedColorModePicker(display: display)
                }
                HDRToggleView(display: display, inForm: true)
            }
            // No header: the slider row says Brightness, as in System Settings.
            Section {
                // The panel's slider (DDC, gamma or the system's own).
                // An HStack, not LabeledContent: the form puts a LabeledContent label at the
                // top of a slider row. labelsHidden, or the form gives the slider's empty
                // label a column and the bar starts late.
                HStack {
                    Text("Brightness")
                    Spacer()
                    BrightnessSliderView(display: display, compact: true, inForm: true)
                        .labelsHidden()
                        .padding(.horizontal, -12)  // the panel's row inset
                        .frame(width: 300)
                }
                if !display.isBuiltin {
                    BrightnessControlPicker(display: display)
                }
                ExtraBrightnessView(display: display, inForm: true)
                if display.isBuiltin, BrightnessBoostService.shared.isEligible(display) {
                    CenteredToggle(title: "Pause Extra Brightness in Low Power Mode", detail: Text("It always turns off while the Mac is hot"),
                                   isOn: $boostPausesInLowPower)
                    CenteredToggle(title: "Ease Off Before the Fans Get Loud", detail: Text("Turns off Extra Brightness when the Mac gets warm, and back on when it cools"),
                                   isOn: $boostEasesOffEarly)
                }
                SystemAutoBrightnessView(display: display)
                    .id(screenChanges)
            }
            Section("Connection") {
                // Shown only where DDC can reach the display (a DisplayLink dock has none).
                if !display.isBuiltin,
                   display.ddcOff || BrightnessService.shared.brightnessControlRow(for: display).visible {
                    // swiftlint:disable:next line_length - localized literal, splitting would change its catalog key
                    CenteredToggle(title: "Monitor Control", detail: Text("Controls the monitor's own brightness, volume and input. Turn it off if the screen goes black when Navaja starts."),
                                   isOn: Binding(
                        get: { !display.ddcOff },
                        set: { DDCService.shared.setOff(!$0, for: display) }
                    ))
                }
                AdvancedInputPicker(display: display)
                // A display stops being main only when another one becomes main.
                Toggle("Main Display", isOn: Binding(get: { display.isMain }, set: { if $0 { makeMain() } }))
                    .disabled(display.isMain)
                if !display.isBuiltin, !display.ddcOff {
                    // On for a monitor that never answers the 0x62 probe read forces write-only
                    // volume (#57); off stops volume commands to a monitor whose DDC stops after
                    // repeated volume writes (#245). Shown whatever Show Volume Sliders says:
                    // the volume keys use DDC volume also with the sliders hidden.
                    CenteredToggle(title: "Volume Control", detail: Text(
                        "Controls the monitor's speakers. Turn it off if the monitor stops responding."),
                                   isOn: Binding(
                        get: { display.volumeSupported },
                        set: { VolumeService.shared.setEnabled($0, for: display) }
                    ))
                }
                if displayManager.displays.count > 1 {
                    CenteredToggle(title: "Picture in Picture",
                                   detail: Text("Shows this display in a small window. macOS asks for Screen Recording. Nothing is saved or sent."),
                                   isOn: Binding(get: { pictures.shown.contains(display.displayID) }, set: { _ in pictures.toggle(display) }))
                }
                // Last, as on the card: it removes the display from this tab.
                if PhysicalDisplayToggleService.shared.isSupported,
                   !PhysicalDisplayToggleService.shared.wouldLeaveNoActiveDisplay(display.displayID) {
                    CenteredRow(title: "Disconnect Display",
                                detail: Text("Stays disconnected until you reconnect it from the menu bar.")) {
                        Button("Disconnect") { disconnect() }.disabled(busy)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls; this one took the wheel
        .onAppear {
            color.reload()
            rotation.reload()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
        ) { _ in
            screenChanges += 1
        }
    }

    /// The panel's split: the native size first, then HiDPI and Non-HiDPI sizes.
    private var resolutionPicker: some View {
        let groups = modes.resolutionGroups, starred = favorites.ids(for: display)
        let others = groups.filter { !starred.contains($0.id) }
        return Picker("Resolution", selection: Binding(
            get: { modes.currentGroup?.id ?? "" },
            set: { id in if let group = groups.first(where: { $0.id == id }) { modes.selectResolution(group) } }
        )) {
            if others.count < groups.count {
                Section("Favorites") {
                    ForEach(groups.filter { starred.contains($0.id) }) { Text(verbatim: $0.menuLabel).tag($0.id) }
                }
            }
            ForEach(others.filter(\.isDefault)) { Text(verbatim: $0.menuLabel).tag($0.id) }
            Section("HiDPI") {
                ForEach(others.filter { $0.isHiDPI && !$0.isDefault }) { Text(verbatim: $0.resolutionString).tag($0.id) }
            }
            Section("Non-HiDPI") {
                ForEach(others.filter { !$0.isHiDPI && !$0.isDefault }) { Text(verbatim: $0.menuLabel).tag($0.id) }
            }
        }
    }

    private func loadProfiles() async {
        let loaded = await ColorProfileService.shared.enumerateProfiles(for: display.displayUUID)
        let current = ColorProfileService.shared.currentProfileURL(for: display.displayID)
        profiles = loaded
        // Match by path: the registry URL and FileManager's can differ in percent-encoding.
        profilePath = loaded.first(where: { $0.path.path == current?.path })?.path ?? current
    }

    private func makeMain() {
        Task { @MainActor in
            if !(await ArrangementService.shared.setAsMainDisplay(display.displayID, among: displayManager.displays)) {
                showError(String(localized: "Could not set the main display"))
            }
        }
    }

    private func disconnect() {
        busy = true
        Task { @MainActor in
            let result = await PhysicalDisplayToggleService.shared.disconnect(display)
            displayManager.refreshDisplays()
            if case .failure(let err) = result { showError(err.description) }
            busy = false
        }
    }

    private func showError(_ text: String) {
        errorText = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            errorText = nil
        }
    }
}

/// The card's Input row as a menu (#196). Choosing another input switches the monitor
/// and disconnects it, so the display leaves this tab; the way back is the Reconnect
/// row in the panel. Until Crisp knows this Mac's input, a choice only marks it.
private struct AdvancedInputPicker: View {
    @ObservedObject var display: DisplayInfo
    @EnvironmentObject var displayManager: DisplayManager
    @ObservedObject private var service = InputSwitchService.shared
    @State private var pending = false
    @State private var message: String?

    private var uuid: String { display.displayUUID }

    var body: some View {
        if service.isAvailable(for: display) {
            CenteredRow(title: "Input", detail: detail) {
                Picker("Input", selection: Binding(get: { service.macInput[uuid] }, set: { if let value = $0 { pick(value) } })) {
                    if service.macInput[uuid] == nil { Text("").tag(UInt16?.none) }
                    ForEach(service.options(for: display), id: \.self) { Text(verbatim: inputLabel($0)).tag(Optional($0)) }
                    if service.offersChoosingAgain(for: display) {
                        Divider()
                        Text("Choose Again…").tag(Optional(Self.chooseAgainTag))
                    }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(pending || service.reading.contains(uuid))
            }
            .task {
                await service.refreshInput(display)
                await service.readListIfNeeded(display)
            }
        }
    }

    /// Menu tag for Choose Again. No input uses 0xFFFF (the codes in the DDC standard are below 0x20).
    private static let chooseAgainTag: UInt16 = .max

    private func pick(_ value: UInt16) {
        if value == Self.chooseAgainTag {
            service.forgetMark(for: display)
            message = nil
        } else {
            choose(value)
        }
    }

    private var detail: Text {
        if let message { return Text(message).foregroundColor(.red) }
        if service.macInput[uuid] == nil {
            return service.markedByUser.contains(uuid)
                ? Text("Choose the input this Mac is plugged into.")
                : Text("Choose the input this Mac is plugged into.")
        }
        if PhysicalDisplayToggleService.shared.wouldLeaveNoActiveDisplay(display.displayID) {
            return Text("This is your only display, so it stays connected.")
        }
        return Text("Switching disconnects this display. Reconnect it from the menu bar to come back.")
    }

    private func choose(_ value: UInt16) {
        guard !pending, value != service.macInput[uuid] else { return }
        guard service.macInput[uuid] != nil else {
            service.mark(value, for: display)
            message = nil
            return
        }
        pending = true
        Task { @MainActor in
            let result = await service.switchInput(display, to: value)
            pending = false
            displayManager.refreshDisplays()
            if case .failure(let error) = result {
                message = error.description
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                message = nil
            }
        }
    }
}

/// A form row with its control centred on the title and the description, used for every
/// row with a description in this window (Didrik, 2026-11-19; a stock form row puts the
/// control level with the title). The fonts are the stock row's, compared in an
/// off-screen render.
struct CenteredRow<Control: View>: View {
    let title: LocalizedStringKey
    let detail: Text
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                detail.font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            control
        }
    }
}

struct CenteredToggle: View {
    let title: LocalizedStringKey
    let detail: Text
    @Binding var isOn: Bool

    var body: some View {
        CenteredRow(title: title, detail: detail) {
            Toggle(title, isOn: $isOn).labelsHidden()
        }
    }
}

/// Crisp's menu bar icon on or off. AppKit keeps the state, and macOS's own Menu Bar
/// hide sets the same flag (measured on macOS 27.3), so Crisp keeps no setting of its own.
/// With the icon hidden, opening Crisp again shows Advanced Settings (#345).
@MainActor final class MenuBarIconVisibility: ObservableObject {
    static let shared = MenuBarIconVisibility()
    weak var item: NSStatusItem?

    var isVisible: Bool {
        get { item?.isVisible ?? true }
        set {
            objectWillChange.send()
            item?.isVisible = newValue
        }
    }
}
