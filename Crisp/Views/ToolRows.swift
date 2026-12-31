import SwiftUI

/// Which tool's window is open over Settings. One place for all of them, so a row, the search
/// and the command palette open the same one.
@MainActor
final class ToolWindow: ObservableObject {
    static let shared = ToolWindow()

    struct Tool: Identifiable { let id: String }
    @Published var tool: Tool?

    /// Tools are drawn in the Settings window. Set by the app, which owns it.
    var showWindow: () -> Void = {}
    var hideWindow: () -> Void = {}

    /// From anywhere, also when Settings is closed.
    func open(_ id: String) {
        showWindow()
        tool = Tool(id: id)
    }

    /// Closes the tool and the window behind it, if it is open.
    func close(_ id: String) async {
        guard tool?.id == id else { return }
        tool = nil
        // The sheet slides away first.
        try? await Task.sleep(for: .milliseconds(450))
        hideWindow()
    }

    /// The tool just found by search. Its row scrolls into view and lights up for a moment.
    @Published private(set) var found: String?
    private var fade: Task<Void, Never>?

    func point(at id: String) {
        found = id
        fade?.cancel()
        fade = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { found = nil }
        }
    }
}

extension View {
    /// Marks the row of a tool, so that search can point at it.
    func foundTool(_ id: String) -> some View { modifier(FoundTool(id: id)) }
}

private struct FoundTool: ViewModifier {
    let id: String
    @ObservedObject private var window = ToolWindow.shared

    func body(content: Content) -> some View {
        let isFound = window.found == id
        content.background {
            if isFound {
                RoundedRectangle(cornerRadius: 6).fill(.tint.opacity(0.2)).padding(.horizontal, -6).padding(.vertical, -4)
                ScrollHere()
            }
        }
    }
}

/// Scrolls the page to itself once. The forms do not scroll, the page around them does.
private struct ScrollHere: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Task { @MainActor in
            // The page is laid out first.
            try? await Task.sleep(for: .milliseconds(150))
            var outer: NSScrollView?, parent = view.superview
            while let next = parent {
                if let scroll = next as? NSScrollView { outer = scroll }
                parent = next.superview
            }
            guard let outer, let document = outer.documentView else { return }
            let row = view.convert(view.bounds, to: document)
            document.scrollToVisible(row.insetBy(dx: 0, dy: -outer.contentView.bounds.height / 3))
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// The tools of one page that are turned on. Nothing at all while there are none.
struct ToolSection: View {
    let page: SettingsPage
    var title: LocalizedStringKey = "Tools"
    var note: LocalizedStringKey?
    @ObservedObject private var modules = ModuleStore.shared

    var body: some View {
        let tools = Self.shown(on: page, modules)
        if !tools.isEmpty {
            Section {
                ForEach(tools, id: \.self) { ToolRow(id: $0).foundTool($0) }
            } header: {
                Text(title)
            } footer: {
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// Without those the page itself always shows, and those drawn as sections of their own.
    static func shown(on page: SettingsPage, _ modules: ModuleStore) -> [String] {
        ToolPlaces.tools(on: page.rawValue).filter {
            !ToolPlaces.alwaysShown.contains($0) && !ownSections.contains($0) && ToolRow.isAvailable($0) && isOn($0, modules)
        }
    }

    static let ownSections: Set<String> = ["super-key", "key-filter", "focus-follows-mouse", "clipboard", "color-dropper", "mac-rescue", "mac-optimize", "speed-test"]

    /// Chosen, or still running from before it was turned off.
    static func isOn(_ id: String, _ modules: ModuleStore = .shared) -> Bool { modules.isEnabled(id) || ToolRow.isRunning(id) }
}

/// A page with nothing but tools.
struct ToolPage: View {
    let page: SettingsPage
    @ObservedObject private var modules = ModuleStore.shared

    var body: some View {
        Form {
            if page == .clipboard, ToolSection.isOn("clipboard", modules) { ClipboardSection() }
            if page == .capture, ToolSection.isOn("color-dropper", modules) { ColorSection() }
            if page == .cleanup, ToolSection.isOn("mac-rescue", modules) { RescueSection() }
            if page == .cleanup, ToolSection.isOn("mac-optimize", modules) { OptimizeSection() }
            ToolSection(page: page)
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
    }
}

/// One tool's settings, or the button that opens it.
struct ToolRow: View {
    let id: String

    static func isAvailable(_ id: String) -> Bool {
        switch id {
        case "bluetooth-sleep": BluetoothSleepService.isAvailable
        case "three-finger-click": ThreeFingerClickService.isAvailable
        case "grayscale": GrayscaleService.shared.isSupported
        default: true
        }
    }

    static func isRunning(_ id: String) -> Bool {
        switch id {
        case "cafe-mode": BatteryModeService.shared.isActive
        case "mouse-wiggler": MouseWigglerService.shared.isEnabled
        case "privacy-dim": PrivacyDimService.shared.isEnabled
        case "keyboard-clean": KeyboardCleanService.shared.isLocked
        case "break-timer": BreakTimerService.shared.isRunning
        case "meeting-mode": MeetingModeService.shared.isActive
        case "game-fps-overlay": GameFPSOverlayService.shared.isEnabled
        case "type-swap": TypeSwapService.shared.isEnabled
        case "display-downscale": !MirroredModeService.shared.activePhysicalIDs.isEmpty
        case "audio-router": AudioRouterService.shared.config.isActive
        case "podcasts": PodcastService.shared.isPlaying || !PodcastService.shared.library.shows.isEmpty
        case "on-air-light": OnAirLightService.shared.config.isEnabled
        case "typing-flow-shield": TypingFlowShieldService.shared.config.isEnabled
        case "skylight": SkylightService.shared.config.isEnabled
        case "space-scenarios": SpaceScenarioService.shared.config.isActive
        case "gamer-pack": GamerPackService.shared.config.isEnabled
        case "voice-studio": VoiceStudioService.shared.isRunning
        case "local-vault": LocalVaultService.shared.isUnlocked
        case "always-on-top": AlwaysOnTopService.shared.isActive
        case "ai-usage-tracker": AIUsageService.shared.config.isEnabled
        case "screenshot-share": ScreenshotShareService.shared.config.isEnabled
        case "keystroke-visualizer": KeystrokeVisualizerService.shared.isEnabled
        case "family-dns": FamilyModeService.shared.isActive
        case "grayscale": GrayscaleService.shared.isEnabled
        case "screen-cleaner": ScreenCleanerService.shared.isActive
        case "launchagent-watchdog": LaunchAgentWatchdogService.shared.isEnabled
        case "mic-monitor": MicCameraMonitorService.shared.isEnabled
        case "clickguard": ClickguardService.shared.isEnabled
        case "three-finger-click": ThreeFingerClickService.shared.isEnabled
        case "corner-dial": CornerDialService.shared.isEnabled
        case "window-drag": WindowDragService.shared.isEnabled
        case "disk-images": DiskImageService.shared.isEnabled
        case "floating-notes": FloatingNotesService.shared.isEnabled
        case "radial-menu": RadialMenuService.shared.isEnabled
        case "app-usage": AppUsageService.shared.isEnabled
        case "text-snippets": SnippetService.shared.isEnabled
        case "dock-clicks": DockService.shared.clicksEnabled
        case "dock-previews": DockService.shared.previewsEnabled
        case "shortcut-trainer": ShortcutTrainerService.shared.isEnabled
        case "clipboard": ClipboardHistoryService.shared.isEnabled
        case "audio-priority": AudioPriorityService.shared.isOn
        case "music-blocker": MusicBlockerService.shared.isEnabled
        case "quit-guard": InputTweaksService.shared.protectsQuit || InputTweaksService.shared.protectsClose
        case "quit-on-close": QuitOnCloseService.shared.isEnabled
        case "green-button": InputTweaksService.shared.greenButtonFills
        case "finder-keys": InputTweaksService.shared.cutsInFinder || InputTweaksService.shared.renamesWithF2
        case "bluetooth-sleep": BluetoothSleepService.shared.isEnabled
        case "output-switch": OutputSwitchService.shared.isOn
        case "power-alerts": PowerAlertsService.shared.isOn
        case "click-rings": ClickRingsService.shared.isEnabled
        case "camera-mirror": CameraMirrorService.shared.isOpen
        case "screen-recording": ScreenRecordingService.shared.isRecording
        case "hardware-log": HardwareLogService.shared.isEnabled
        case "system-alerts": SystemAlertsService.shared.isOn
        case "scheduled-cleaning": CleaningService.shared.plan.isOn
        default: false
        }
    }

    var body: some View {
        switch id {
        case "cafe-mode": CafeModeRow()
        case "mouse-wiggler": MouseWigglerRow()
        case "privacy-dim": PrivacyDimRow()
        case "keyboard-clean": KeyboardCleanRow()
        case "break-timer": BreakTimerRow()
        case "meeting-mode": MeetingModeRow()
        case "game-fps-overlay": GameFPSOverlayRow()
        case "type-swap": TypeSwapRow()
        case "display-downscale": DisplayDownscaleRow()
        case "audio-router": AudioRouterRow()
        case "podcasts": PodcastRow()
        case "on-air-light": OnAirLightRow()
        case "typing-flow-shield": TypingFlowShieldRow()
        case "skylight": SkylightRow()
        case "keystroke-visualizer": KeystrokeVisualizerRow()
        case "family-dns": FamilyDNSRow()
        case "tracker-zapper": TrackerZapperRow()
        case "grayscale": GrayscaleRow()
        case "screen-cleaner": ScreenCleanerRow()
        case "launchagent-watchdog": LaunchagentWatchdogRow()
        case "mic-monitor": MicMonitorRow()
        case "clickguard": ClickguardRow()
        case "three-finger-click": ThreeFingerClickRow()
        case "corner-dial": CornerDialRow()
        case "workspaces": WorkspacesRow()
        case "space-scenarios": SpaceScenarioRow()
        case "gamer-pack": GamerPackRow()
        case "voice-studio": VoiceStudioRow()
        case "local-vault": LocalVaultRow()
        case "always-on-top": AlwaysOnTopRow()
        case "ai-usage-tracker": AIUsageRow()
        case "screenshot-share": ScreenshotShareRow()
        case "app-usage": AppUsageRow()
        case "text-snippets": SnippetsRow()
        case "dock-clicks", "dock-previews": DockRows(tool: id)
        case "window-drag": WindowDragRow()
        case "window-switcher": WindowSwitcherRow()
        case "shortcut-trainer": ShortcutTrainerRow()
        case "music-blocker", "quit-guard", "quit-on-close", "green-button", "finder-keys", "bluetooth-sleep": TweakRows(tool: id)
        case "audio-priority", "output-cycle": AudioPriorityRows(tool: id)
        case "output-switch", "power-alerts", "plain-paste", "text-extractor", "pointer-tools", "file-usage", "image-converter": QuickToolRows(tool: id)
        case "click-rings", "camera-mirror", "battery-estimate", "security-check", "display-advice", "hardware-log": WatchToolRows(tool: id)
        case "pixel-ruler": PixelRulerRow()
        case "system-alerts": SystemAlertRows()
        case "speed-test": SpeedTestRow()
        default: OpenToolRow(id: id)
        }
    }
}

/// The tools that are only a window: what it does and a button.
private struct OpenToolRow: View {
    let id: String

    var body: some View {
        switch id {
        case "disk-cleaner":
            CenteredRow(title: "App Uninstaller & Cache Cleaner", detail: Text("Remove apps and clear old caches")) {
                Button("Open…") { ToolWindow.shared.open("disk-cleaner") }
            }
        case "command-palette":
            CenteredRow(title: "Command Palette", detail: Text("Type to open tools, do math, or paste saved text and emoji")) {
                Button("Open…") { ToolWindow.shared.open("command-palette") }
            }
        case "mini-calendar":
            CenteredRow(title: "Mini Calendar", detail: Text("See the month")) {
                Button("Open…") { ToolWindow.shared.open("mini-calendar") }
            }
        case "screen-recording":
            CenteredRow(title: "Screen Recording", detail: Text("Record your screen, trim the video and save it as a GIF")) {
                Button("Open…") { ToolWindow.shared.open("screen-recording") }
            }
        case "screenshot-annotate":
            CenteredRow(title: "Screenshot & Annotate", detail: Text("Take a screenshot, draw on it and cover private details")) {
                Button("Open…") { ToolWindow.shared.open("screenshot-annotate") }
            }
        case "private-translate":
            CenteredRow(title: "Private Translate", detail: Text("Translate on your Mac. Nothing is sent or saved.")) {
                Button("Open…") { ToolWindow.shared.open("private-translate") }
            }
        case "all-shortcuts":
            CenteredRow(title: "Navaja Shortcuts", detail: Text("See and change every Navaja shortcut in one list")) {
                Button("Show…") { ToolWindow.shared.open("all-shortcuts") }
            }
        case "quit-apps":
            CenteredRow(title: "Quit Several Apps", detail: Text("Choose from a list of open apps and quit them together")) {
                Button("Choose…") { ToolWindow.shared.open("quit-apps") }
            }
        case "auto-calculator":
            CenteredRow(title: "Calculator", detail: Text("Do math, convert units, or add up a list of numbers")) {
                Button("Open…") { ToolWindow.shared.open("auto-calculator") }
            }
        case "shortcut-cheatsheet":
            CenteredRow(title: "Shortcut Cheat Sheet", detail: Text("See the shortcuts of any open app")) {
                Button("Open…") { ToolWindow.shared.open("shortcut-cheatsheet") }
            }
        case "dns-picker":
            CenteredRow(title: "DNS Picker & Speed Test", detail: Text("Choose a DNS service and test which is fastest")) {
                Button("Open…") { ToolWindow.shared.open("dns-picker") }
            }
        case "disk-analyzer":
            CenteredRow(title: "Disk Space Analyzer", detail: Text("See which folders use the most space")) {
                Button("Open…") { ToolWindow.shared.open("disk-analyzer") }
            }
        case "disk-images": DiskImageRow()
        case "wallpaper-picker":
            CenteredRow(title: "Wallpaper Picker", detail: Text("Use your own pictures or free 4K ones, on one display or split across all")) {
                Button("Open…") { ToolWindow.shared.open("wallpaper-picker") }
            }
        case "floating-notes": FloatingNotesRow()
        case "radial-menu": RadialMenuRow()
        case "processes":
            CenteredRow(title: "Processes & Ports", detail: Text("See what's slowing your Mac down or using a port, and stop it")) {
                Button("Open…") { ToolWindow.shared.open("processes") }
            }
        case "app-updates":
            CenteredRow(title: "App Updates", detail: Text("Find newer versions of your apps, wherever you got them")) {
                Button("Open…") { ToolWindow.shared.open("app-updates") }
            }
        case "scheduled-cleaning":
            CenteredRow(title: "Scheduled Cleaning", detail: Text("Move old installers, caches and logs to the Trash on a schedule")) {
                Button("Open…") { ToolWindow.shared.open("scheduled-cleaning") }
            }
        case "chat-files":
            CenteredRow(title: "Chat App Files", detail: Text("Find files that chat apps left in Downloads")) {
                Button("Open…") { ToolWindow.shared.open("chat-files") }
            }
        case "homebrew":
            CenteredRow(title: "Homebrew", detail: Text("Install, update and remove Homebrew apps")) {
                Button("Open…") { ToolWindow.shared.open("homebrew") }
            }
        case "hosts-file":
            CenteredRow(title: "Hosts File", detail: Text("Block websites, or send a name to another address")) {
                Button("Edit…") { ToolWindow.shared.open("hosts-file") }
            }
        case "privacy-hardening":
            CenteredRow(title: "Apple Ads & Analytics", detail: Text("Turn off Apple's ads, web suggestions and Siri analytics")) {
                Button("Open…") { ToolWindow.shared.open("privacy-hardening") }
            }
        case "file-inspector":
            CenteredRow(title: "File Checker", detail: Text("See who made an app or download, and if it was changed")) {
                Button("Inspect…") { ToolWindow.shared.open("file-inspector") }
            }
        case "terminal-themes":
            CenteredRow(title: "Terminal Themes", detail: Text("Colors for Terminal and Ghostty")) {
                Button("Open…") { ToolWindow.shared.open("terminal-themes") }
            }
        case "color-contrast":
            CenteredRow(title: "Color Contrast Checker", detail: Text("Check if text is easy to read on its background")) {
                Button("Open…") { ToolWindow.shared.open("color-contrast") }
            }
        case "bulk-renamer":
            CenteredRow(title: "Bulk File Renamer", detail: Text("Rename many files at once")) {
                Button("Open…") { ToolWindow.shared.open("bulk-renamer") }
            }
        case "artifact-purger":
            CenteredRow(title: "Build Folder Cleaner", detail: Text("Find old build folders, such as node_modules")) {
                Button("Open…") { ToolWindow.shared.open("artifact-purger") }
            }
        case "installer-sweeper":
            CenteredRow(title: "Old Installer Cleaner", detail: Text("Find old installers in Downloads and on the desktop")) {
                Button("Open…") { ToolWindow.shared.open("installer-sweeper") }
            }
        default: EmptyView()
        }
    }
}

// MARK: - Tools with settings of their own

private struct CafeModeRow: View {
    @EnvironmentObject private var displayManager: DisplayManager
    @ObservedObject private var batteryMode = BatteryModeService.shared

    var body: some View {
        Toggle("Café / Flight Mode", isOn: Binding(
            get: { batteryMode.isActive },
            set: { batteryMode.setActive($0, displays: displayManager.displays) }
        ))
        if batteryMode.isActive {
            Picker("Brightness Limit", selection: $batteryMode.targetPercent) {
                ForEach([30, 40, 45, 50, 60, 70], id: \.self) { level in
                    Text(verbatim: "\(level)%").tag(level)
                }
            }
            .onChange(of: batteryMode.targetPercent) { _, _ in
                batteryMode.reapplyCapIfActive(displays: displayManager.displays)
            }
        }
        if let message = batteryMode.statusMessage {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct MouseWigglerRow: View {
    @ObservedObject private var wiggler = MouseWigglerService.shared

    var body: some View {
        Toggle("Mouse Wiggler", isOn: $wiggler.isEnabled)
        if wiggler.isEnabled {
            Picker("Move Every", selection: $wiggler.intervalSeconds) {
                Text("15 seconds").tag(15)
                Text("30 seconds").tag(30)
                Text("1 minute").tag(60)
                Text("2 minutes").tag(120)
            }
            Picker("Auto-Stop After", selection: $wiggler.autoStopMinutes) {
                Text("30 minutes").tag(30)
                Text("1 hour").tag(60)
                Text("2 hours").tag(120)
                Text("Never").tag(0)
            }
        }
    }
}

private struct PrivacyDimRow: View {
    @ObservedObject private var privacyDim = PrivacyDimService.shared

    var body: some View {
        Toggle("Privacy Dim", isOn: $privacyDim.isEnabled)
        if privacyDim.isEnabled {
            LabeledContent("Tint Strength") {
                Slider(value: $privacyDim.strength, in: 0.35...0.85)
                    .frame(width: 140)
            }
            ActionShortcutRow(label: "Privacy Dim Shortcut", action: .togglePrivacyDim)
        }
    }
}

private struct KeyboardCleanRow: View {
    @ObservedObject private var keyboardClean = KeyboardCleanService.shared

    var body: some View {
        HStack {
            Text("Clean Keyboard Lock")
            Spacer()
            if keyboardClean.isLocked {
                Button("Unlock (\(keyboardClean.secondsRemaining)s)") {
                    keyboardClean.unlock()
                }
            } else {
                Button("Lock 30s") { keyboardClean.lock(seconds: 30) }
                Button("60s") { keyboardClean.lock(seconds: 60) }
            }
        }
        if let message = keyboardClean.statusMessage {
            Text(message)
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

private struct BreakTimerRow: View {
    @ObservedObject private var breakTimer = BreakTimerService.shared

    var body: some View {
        Toggle("Break & Focus Timer", isOn: $breakTimer.isRunning)
        if breakTimer.isRunning {
            HStack {
                Picker("Interval", selection: $breakTimer.preset) {
                    ForEach(BreakTimerService.Preset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                Text(breakTimer.formattedRemaining)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            CenteredToggle(title: "Gentle Reminder", detail: Text("The screen glows for three seconds. No reminders during calls or in full screen."), isOn: $breakTimer.isGentle)
        }
    }
}

private struct MeetingModeRow: View {
    @ObservedObject private var meetingMode = MeetingModeService.shared

    var body: some View {
        CenteredRow(title: "Meeting Mode", detail: Text(meetingMode.isActive ? "On. Click to end it and get your settings back." : "Get ready for a call. Your settings come back after.")) {
            Button(meetingMode.isActive ? "Manage…" : "Open…") { ToolWindow.shared.open("meeting-mode") }
        }
    }
}

private struct GameFPSOverlayRow: View {
    @ObservedObject private var gameFPSOverlay = GameFPSOverlayService.shared

    var body: some View {
        CenteredRow(title: "Game FPS Overlay", detail: Text(GameFPSOverlayCore.statusSummary(isEnabled: gameFPSOverlay.isEnabled, corner: gameFPSOverlay.config.corner, minimalFPSOnly: gameFPSOverlay.config.minimalFPSOnly))) {
            Button(gameFPSOverlay.isEnabled ? "Configure…" : "Open…") { ToolWindow.shared.open("game-fps-overlay") }
        }
    }
}

private struct TypeSwapRow: View {
    @ObservedObject private var typeSwap = TypeSwapService.shared

    var body: some View {
        CenteredRow(title: "TypeSwap", detail: Text(TypeSwapCore.statusSummary(isEnabled: typeSwap.isEnabled, slotCount: typeSwap.slots.count, shortcutTitle: typeSwap.config.activeShortcutTitle))) {
            Button(typeSwap.isEnabled ? "Configure…" : "Open…") { ToolWindow.shared.open("type-swap") }
        }
    }
}

private struct DisplayDownscaleRow: View {
    @EnvironmentObject private var displayManager: DisplayManager
    @ObservedObject private var mirroredMode = MirroredModeService.shared

    var body: some View {
        CenteredRow(title: "More Screen Space", detail: Text(DisplayDownscaleCore.statusSummary(externalCount: displayManager.displays.filter { !$0.isBuiltin }.count, activeCount: mirroredMode.activePhysicalIDs.count))) {
            Button(!mirroredMode.activePhysicalIDs.isEmpty ? "Configure…" : "Open…") { ToolWindow.shared.open("display-downscale") }
        }
    }
}

private struct AudioRouterRow: View {
    @ObservedObject private var audioRouter = AudioRouterService.shared

    var body: some View {
        CenteredRow(title: "Output per App", detail: Text(AudioRouterCore.statusSummary(config: audioRouter.config))) {
            Button(audioRouter.config.isActive ? "Configure…" : "Open…") { ToolWindow.shared.open("audio-router") }
        }
    }
}

private struct SpaceScenarioRow: View {
    @ObservedObject private var service = SpaceScenarioService.shared

    var body: some View {
        CenteredRow(title: "Named Spaces & Scenarios", detail: Text(SpaceScenarioCore.statusSummary(config: service.config))) {
            Button(service.config.isActive ? "Manage…" : "Open…") { ToolWindow.shared.open("space-scenarios") }
        }
    }
}

private struct GamerPackRow: View {
    @ObservedObject private var service = GamerPackService.shared

    var body: some View {
        CenteredRow(title: "Gamer & Controller Pack", detail: Text(GamerPackCore.statusSummary(config: service.config, connectedCount: service.controllers.count))) {
            Button(service.config.isEnabled ? "Configure…" : "Open…") { ToolWindow.shared.open("gamer-pack") }
        }
    }
}

private struct VoiceStudioRow: View {
    @ObservedObject private var service = VoiceStudioService.shared

    var body: some View {
        CenteredRow(title: "Voice Isolation & Voice Changer", detail: Text(VoiceStudioCore.statusSummary(isRunning: service.isRunning, config: service.config))) {
            Button(service.isRunning ? "Live…" : "Open…") { ToolWindow.shared.open("voice-studio") }
        }
    }
}

private struct LocalVaultRow: View {
    @ObservedObject private var service = LocalVaultService.shared

    var body: some View {
        CenteredRow(title: "Password Vault & 2FA", detail: Text(service.statusSummary)) {
            Button(service.isUnlocked ? "Open…" : service.hasVault ? "Unlock…" : "Set Up…") { ToolWindow.shared.open("local-vault") }
        }
    }
}

private struct AlwaysOnTopRow: View {
    @ObservedObject private var service = AlwaysOnTopService.shared

    var body: some View {
        CenteredRow(
            title: "Always on Top",
            detail: Text(AlwaysOnTopCore.statusSummary(pinnedCount: service.pinned.count, mode: service.config.mode))
        ) {
            Button(service.isActive ? "Manage…" : "Pin Window…") { ToolWindow.shared.open("always-on-top") }
        }
    }
}

private struct AIUsageRow: View {
    @ObservedObject private var service = AIUsageService.shared

    var body: some View {
        CenteredRow(
            title: "AI Usage Tracker",
            detail: Text(AIUsageCore.statusSummary(summary: service.summary, config: service.config))
        ) {
            Button("Open…") { ToolWindow.shared.open("ai-usage-tracker") }
        }
    }
}

private struct ScreenshotShareRow: View {
    @ObservedObject private var service = ScreenshotShareService.shared

    var body: some View {
        CenteredRow(
            title: "Screenshot Share Links",
            detail: Text(ScreenshotShareCore.statusSummary(config: service.config, historyCount: service.history.count))
        ) {
            Button("Configure…") { ToolWindow.shared.open("screenshot-share") }
        }
    }
}

private struct PodcastRow: View {
    @ObservedObject private var podcasts = PodcastService.shared

    var body: some View {
        CenteredRow(
            title: "Podcasts",
            detail: Text(podcasts.isPlaying
                ? (podcasts.currentEpisode?.title ?? "Playing")
                : (podcasts.library.shows.isEmpty ? "Import OPML or add an RSS feed" : "\(podcasts.library.shows.count) shows"))
        ) {
            Button(podcasts.library.shows.isEmpty ? "Open…" : "Manage…") { ToolWindow.shared.open("podcasts") }
        }
    }
}

private struct OnAirLightRow: View {
    @ObservedObject private var service = OnAirLightService.shared
    @ObservedObject private var keyboard = ExternalKeyboardLightService.shared

    var body: some View {
        CenteredRow(
            title: "Keyboard \"ON AIR\" Light",
            detail: Text(OnAirLightCore.statusSummary(
                isEnabled: service.config.isEnabled,
                isOnAir: service.isOnAir,
                isKeyboardConnected: keyboard.isConnected,
                hasInputMonitoring: keyboard.hasAccess
            ))
        ) {
            Button(service.config.isEnabled ? "Configure…" : "Open…") { ToolWindow.shared.open("on-air-light") }
        }
    }
}

private struct TypingFlowShieldRow: View {
    @ObservedObject private var service = TypingFlowShieldService.shared

    var body: some View {
        CenteredRow(
            title: "Typing Flow Shield",
            detail: Text(TypingFlowTracker.statusSummary(
                isEnabled: service.config.isEnabled,
                isActive: service.isShieldActive,
                hasPermission: service.hasPermission
            ))
        ) {
            Button(service.config.isEnabled ? "Configure…" : "Open…") { ToolWindow.shared.open("typing-flow-shield") }
        }
    }
}

private struct SkylightRow: View {
    @ObservedObject private var service = SkylightService.shared

    var body: some View {
        CenteredRow(
            title: "Windowless-Room Skylight",
            detail: Text(SkylightCore.statusSummary(isEnabled: service.config.isEnabled, sample: service.currentSample))
        ) {
            Button(service.config.isEnabled ? "Configure…" : "Open…") { ToolWindow.shared.open("skylight") }
        }
    }
}

private struct KeystrokeVisualizerRow: View {
    @ObservedObject private var keystrokeVisualizer = KeystrokeVisualizerService.shared

    var body: some View {
        Toggle("Show Keystrokes", isOn: $keystrokeVisualizer.isEnabled)
        if let keyStatus = keystrokeVisualizer.statusMessage {
            Text(keyStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct FamilyDNSRow: View {
    @ObservedObject private var familyMode = FamilyModeService.shared

    var body: some View {
        CenteredRow(
            title: "Family & Kid Mode",
            detail: Text(familyMode.isActive && familyMode.timerEnabled
                ? "On. \(FamilyModeCore.formatRemaining(familyMode.secondsRemaining)) left."
                : "Block unsafe sites, set a time limit and limit the volume")
        ) {
            Button("Open…") { ToolWindow.shared.open("family-dns") }
        }
    }
}

private struct TrackerZapperRow: View {
    @ObservedObject private var trackerZapper = TrackerZapperService.shared

    var body: some View {
        CenteredRow(title: "Link Tracker Remover", detail: Text("Remove tracking codes from the link you copied")) {
            Button("Clean") { trackerZapper.cleanClipboard() }
        }
        if let zapStatus = trackerZapper.lastStatus {
            Text(zapStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct GrayscaleRow: View {
    @ObservedObject private var grayscale = GrayscaleService.shared

    var body: some View {
        Toggle("Grayscale", isOn: Binding(
            get: { grayscale.isEnabled },
            set: { grayscale.setEnabled($0) }
        ))
    }
}

private struct ScreenCleanerRow: View {
    @ObservedObject private var screenCleaner = ScreenCleanerService.shared

    var body: some View {
        CenteredRow(title: "Screen Cleaner", detail: Text("Turns every screen black so you can wipe it. Press Esc to close.")) {
            Button(screenCleaner.isActive ? "Stop" : "Start") {
                screenCleaner.toggle()
            }
        }
    }
}

private struct LaunchagentWatchdogRow: View {
    @ObservedObject private var watchdog = LaunchAgentWatchdogService.shared

    var body: some View {
        Toggle("Startup Item Alerts", isOn: $watchdog.isEnabled)
        if watchdog.isEnabled {
            HStack {
                if let msg = watchdog.statusMessage {
                    Text(msg).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Accept List") { watchdog.acceptCurrentAsBaseline() }
                    .controlSize(.small)
            }
            ForEach(watchdog.alerts) { alert in
                HStack {
                    Text(verbatim: alert.name)
                        .font(.caption.monospaced())
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Reveal") { watchdog.reveal(alert) }
                        .controlSize(.mini)
                    Button("Allow") { watchdog.dismissAlert(alert) }
                        .controlSize(.mini)
                }
            }
        }
    }
}

private struct MicMonitorRow: View {
    @ObservedObject private var micMonitor = MicCameraMonitorService.shared

    var body: some View {
        Toggle("Mic Activity Monitor", isOn: $micMonitor.isEnabled)
        if micMonitor.isEnabled {
            HStack {
                Circle()
                    .fill(micMonitor.isMicInUse ? Color.orange : Color.secondary.opacity(0.4))
                    .frame(width: 8, height: 8)
                Text(micMonitor.isMicInUse ? "Microphone is active" : "Microphone is idle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !micMonitor.events.isEmpty {
                    Button("Clear") { micMonitor.clearLog() }
                        .controlSize(.mini)
                }
            }
            ForEach(micMonitor.events.prefix(4)) { event in
                HStack {
                    Text(event.timestamp, style: .time)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                    Text(event.message)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
    }
}

private struct ClickguardRow: View {
    @ObservedObject private var clickguard = ClickguardService.shared

    var body: some View {
        Toggle("Double-Click Fix", isOn: $clickguard.isEnabled)
        if clickguard.isEnabled {
            Stepper("Debounce: \(clickguard.debounceMs) ms", value: $clickguard.debounceMs, in: 20...150, step: 5)
                .font(.caption.monospacedDigit())
            if clickguard.blockedCount > 0 {
                Text(clickguard.blockedCount == 1 ? "Stopped 1 extra click." : "Stopped \(clickguard.blockedCount) extra clicks.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        if let cgMsg = clickguard.statusMessage, !clickguard.isEnabled {
            Text(cgMsg)
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

private struct ThreeFingerClickRow: View {
    @ObservedObject private var service = ThreeFingerClickService.shared

    var body: some View {
        CenteredToggle(title: "3-Finger Middle Click", detail: Text("Tap a link with three fingers to open it in a new tab"),
                       isOn: $service.isEnabled)
        if service.isEnabled {
            AccessNote(isNeeded: service.needsAccess)
            if ThreeFingerClickService.looksUpWords {
                Text("macOS uses this tap to look up words. In System Settings > Trackpad, change Look Up & Data Detectors.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }
}

private struct WindowDragRow: View {
    @ObservedObject private var service = WindowDragService.shared

    var body: some View {
        CenteredToggle(title: "Move & Resize from Anywhere", detail: Text("Hold the keys and drag any part of a window. Drag with the right button to resize."), isOn: $service.isEnabled)
        if service.isEnabled {
            AccessNote(isNeeded: service.needsAccess)
            Picker("Keys to Hold", selection: $service.keys) {
                ForEach(WindowDragService.HoldKeys.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
            }
            .padding(.leading, 16)
        }
    }
}

private struct CornerDialRow: View {
    @ObservedObject private var service = CornerDialService.shared

    var body: some View {
        CenteredToggle(title: "Corner Dial", detail: Text("Scroll in a corner of the screen to change a setting"), isOn: $service.isEnabled)
        if service.isEnabled {
            AccessNote(isNeeded: service.needsAccess)
            picker("Top Left", .topLeft)
            picker("Top Right", .topRight)
            picker("Bottom Left", .bottomLeft)
            picker("Bottom Right", .bottomRight)
        }
    }

    private func picker(_ title: LocalizedStringKey, _ corner: CornerDial.Corner) -> some View {
        Picker(selection: Binding(get: { service.action(of: corner) }, set: { service.set($0, for: corner) })) {
            Text("Off").tag(CornerDial.Action.nothing)
            Text("Brightness").tag(CornerDial.Action.brightness)
            Text("Volume").tag(CornerDial.Action.volume)
            Text("Keyboard Light").tag(CornerDial.Action.keyboardLight)
        } label: {
            Text(title)
            if service.action(of: corner) != .nothing, CornerDialService.isHotCorner(corner) {
                Text("This is also a Hot Corner in macOS. Stop just short of the corner.")
            }
        }
        .padding(.leading, 16)
    }
}

private struct ShortcutTrainerRow: View {
    @ObservedObject private var service = ShortcutTrainerService.shared

    var body: some View {
        CenteredToggle(title: "Shortcut Trainer", detail: Text("Click a menu item to see its keyboard shortcut"), isOn: $service.isEnabled)
        if service.isEnabled { AccessNote(isNeeded: service.needsAccess) }
    }
}

private struct SystemAlertRows: View {
    @ObservedObject private var alerts = SystemAlertsService.shared

    var body: some View {
        CenteredToggle(title: "Heat Alerts", detail: Text("When your Mac stays hot for 2 minutes"), isOn: $alerts.watchesHeat)
        CenteredToggle(title: "Processor Alerts", detail: Text("When the processor is over 80% for 5 minutes"), isOn: $alerts.watchesProcessor)
        CenteredToggle(title: "Memory Alerts", detail: Text("When memory runs low for 5 minutes"), isOn: $alerts.watchesMemory)
        CenteredToggle(title: "Disk Space Alerts", detail: Text("When your disk is nearly full"), isOn: $alerts.watchesDisk)
        if alerts.watchesDisk {
            Picker("Alert Below", selection: $alerts.diskLimit) {
                ForEach(SystemAlertsService.diskLimits, id: \.self) { Text(verbatim: "\($0) GB").tag($0) }
            }
        }
    }
}

private struct PixelRulerRow: View {
    @ObservedObject private var pixelRuler = PixelRulerService.shared

    var body: some View {
        CenteredRow(title: "Pixel Ruler", detail: Text("Measure anything on screen in pixels")) {
            HStack(spacing: 8) {
                if let last = pixelRuler.lastMeasurement {
                    Text(verbatim: last).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Button(pixelRuler.isActive ? "Close" : "Measure") { pixelRuler.toggle() }
            }
        }
        ActionShortcutRow(label: "Pixel Ruler Shortcut", action: .measurePixels)
    }
}

private struct ColorSection: View {
    @ObservedObject private var colorDropper = ColorDropperService.shared

    var body: some View {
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
            Text("Color Dropper")
        } footer: {
            if !colorDropper.recent.isEmpty {
                Text("Click a color to copy it again.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct ClipboardSection: View {
    @ObservedObject private var clipboard = ClipboardHistoryService.shared
    @State private var showingClipboard = false
    @State private var clipboardPicker = ClipboardPicker(usesKeys: false)

    var body: some View {
        Section {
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
        } header: {
            Text("Clipboard History")
        } footer: {
            Text("Keeps text, pictures and files you copy. It is never saved to disk and skips password managers. Pinned items are not cleared automatically. The shortcut opens it over any app and pastes what you choose.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Muting the microphone, and the speakers when headphones go.
struct MuteSection: View {
    @ObservedObject private var mic = MicMuteService.shared
    @ObservedObject private var audioGuard = AudioGuardService.shared

    var body: some View {
        Section("Mute") {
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
            Toggle("Mute Speakers When Headphones Disconnect", isOn: $audioGuard.isEnabled)
        }
        .onAppear { mic.refresh() }
    }
}

private struct RescueSection: View {
    @ObservedObject private var rescue = MacRescueService.shared

    var body: some View {
        Section {
            ForEach(MacRescueService.Action.allCases) { action in
                CenteredRow(title: LocalizedStringKey(stringLiteral: action.title), detail: Text(verbatim: action.detail)) {
                    Button(rescue.runningAction == action ? "Running…" : "Restart") {
                        rescue.run(action)
                    }
                    .disabled(rescue.runningAction != nil)
                }
            }
            if let message = rescue.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Fix My Mac")
        } footer: {
            Text("Restarts the part that is stuck. Your files and windows are safe.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct OptimizeSection: View {
    @ObservedObject private var optimize = MacOptimizeService.shared
    @State private var showingLaunchAgents = false

    var body: some View {
        Section {
            ForEach(MacOptimizeService.Action.allCases) { action in
                CenteredRow(title: LocalizedStringKey(stringLiteral: action.title), detail: Text(verbatim: action.detail)) {
                    Button(optimize.runningAction == action ? "Running…" : "Run") {
                        optimize.run(action)
                    }
                    .disabled(optimize.runningAction != nil)
                }
            }
            CenteredRow(title: "Startup Items", detail: Text("See what starts when you log in")) {
                Button(optimize.isScanningAgents ? "Scanning…" : "Inspect…") {
                    optimize.scanUserLaunchAgents()
                    showingLaunchAgents = true
                }
                .disabled(optimize.isScanningAgents)
            }
            .popover(isPresented: $showingLaunchAgents) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Startup Items")
                        .font(.headline)
                    if optimize.isScanningAgents {
                        ProgressView()
                            .controlSize(.small)
                    } else if optimize.launchAgents.isEmpty {
                        Text("Nothing found.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(optimize.launchAgents) { entry in
                                    HStack {
                                        Text(entry.name)
                                            .font(.caption)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        Button("Reveal") {
                                            optimize.reveal(entry)
                                        }
                                        .controlSize(.mini)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(12)
                // Opens before the scan ends, and a popover does not grow with its content.
                .frame(width: 320, height: 260, alignment: .topLeading)
            }
            if let message = optimize.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Optimize")
        } footer: {
            Text("Nothing is deleted unless you click.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// A tool's window, over Settings.
struct ToolSheet: View {
    let id: String
    let choose: (String) -> Void

    var body: some View {
        switch id {
        case "command-palette": CommandPaletteView(onSelectTool: choose)
        case "goon-mode": GoonModeView()
        case "file-usage": FileUsageView()
        case "image-converter": ImageConverterView()
        case "security-check": SecurityCheckView()
        case "hardware-log": HardwareLogView()
        case "display-advice": DisplayAdviceView()
        case "disk-cleaner": MoleToolsView()
        case "family-dns": FamilyModeView()
        case "mini-calendar": MiniCalendarView()
        case "screenshot-annotate": ScreenshotAnnotatorView()
        case "screen-recording": ScreenRecordingView()
        case "private-translate": PrivateTranslateView()
        case "meeting-mode": MeetingModeView()
        case "game-fps-overlay": GameFPSOverlayView()
        case "type-swap": TypeSwapView()
        case "display-downscale": DisplayDownscaleView()
        case "audio-router": AudioRouterView()
        case "podcasts": PodcastView()
        case "on-air-light": OnAirLightView()
        case "typing-flow-shield": TypingFlowShieldView()
        case "skylight": SkylightView()
        case "auto-calculator": AutoCalculatorView()
        case "quit-apps": QuitAppsView()
        case "workspaces": WorkspacesView()
        case "space-scenarios": SpaceScenarioView()
        case "gamer-pack": GamerPackView()
        case "voice-studio": VoiceStudioView()
        case "local-vault": LocalVaultView()
        case "always-on-top": AlwaysOnTopView()
        case "ai-usage-tracker": AIUsageView()
        case "screenshot-share": ScreenshotShareView()
        case "app-usage": AppUsageView()
        case "text-snippets": SnippetsView()
        case "all-shortcuts": AllShortcutsView()
        case "shortcut-cheatsheet": ShortcutCheatSheetView()
        case "dns-picker": DNSPickerView()
        case "disk-analyzer": DiskAnalyzerView()
        case "privacy-hardening": PrivacyHardeningView()
        case "hosts-file": HostsFileView()
        case "homebrew": BrewView()
        case "wallpaper-picker": WallpaperView()
        case "floating-notes": FloatingNotesView()
        case "radial-menu": RadialMenuEditor()
        case "processes": ProcessView()
        case "app-updates": AppUpdatesView()
        case "file-inspector": FileInspectorView()
        case "terminal-themes": TerminalThemeView()
        case "color-contrast": ColorContrastView()
        case "bulk-renamer": BulkRenamerView()
        case "artifact-purger": ArtifactPurgerView()
        case "installer-sweeper": InstallerSweeperView()
        case "scheduled-cleaning": ScheduledCleaningView()
        case "chat-files": ChatFilesView()
        default: EmptyView()
        }
    }
}
