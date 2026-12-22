import SwiftUI

/// Settings > Power & Cables: the battery, what each port is doing, and USB devices.
/// Read every two seconds, and only while the page is open.
struct AdvancedPowerTab: View {
    @EnvironmentObject var displayManager: DisplayManager
    @State private var battery: BatteryInfo?
    @State private var ports: [PortInfo] = []
    @State private var devices: [USBDeviceInfo] = []
    @ObservedObject private var wiggler = MouseWigglerService.shared
    @ObservedObject private var privacyDim = PrivacyDimService.shared
    @ObservedObject private var keyboardClean = KeyboardCleanService.shared
    @ObservedObject private var breakTimer = BreakTimerService.shared
    @ObservedObject private var batteryMode = BatteryModeService.shared
    @ObservedObject private var rescue = MacRescueService.shared
    @ObservedObject private var optimize = MacOptimizeService.shared
    @ObservedObject private var trackerZapper = TrackerZapperService.shared
    @ObservedObject private var grayscale = GrayscaleService.shared
    @ObservedObject private var screenCleaner = ScreenCleanerService.shared
    @ObservedObject private var watchdog = LaunchAgentWatchdogService.shared
    @ObservedObject private var clickguard = ClickguardService.shared
    @ObservedObject private var micMonitor = MicCameraMonitorService.shared
    @ObservedObject private var keystrokeVisualizer = KeystrokeVisualizerService.shared
    @ObservedObject private var familyMode = FamilyModeService.shared
    @ObservedObject private var meetingMode = MeetingModeService.shared
    @ObservedObject private var gameFPSOverlay = GameFPSOverlayService.shared
    @ObservedObject private var typeSwap = TypeSwapService.shared
    @ObservedObject private var mirroredMode = MirroredModeService.shared
    @ObservedObject private var audioRouter = AudioRouterService.shared
    @ObservedObject private var moduleStore = ModuleStore.shared
    @State private var showingModulePicker = false
    @State private var showingFamilyMode = false
    @State private var showingMiniCalendar = false
    @State private var showingScreenshotAnnotator = false
    @State private var showingPrivateTranslate = false
    @State private var showingMeetingMode = false
    @State private var showingGameFPSOverlay = false
    @State private var showingTypeSwap = false
    @State private var showingDisplayDownscale = false
    @State private var showingAudioRouter = false
    @State private var showingGoonMode = false
    @State private var konamiTracker = GoonModeCore.KonamiTracker()
    @State private var konamiMonitor: Any?
    @State private var showingCommandPalette = false
    @State private var showingAutoCalculator = false
    @State private var showingShortcutCheatSheet = false
    @State private var showingMoleTools = false
    @State private var showingLaunchAgents = false
    @State private var showingDNSPicker = false
    @State private var showingDiskAnalyzer = false
    @State private var showingPrivacyHardening = false
    @State private var showingFileInspector = false
    @State private var showingTerminalThemes = false
    @State private var showingColorContrast = false
    @State private var showingBulkRenamer = false
    @State private var showingArtifactPurger = false
    @State private var showingInstallerSweeper = false

    var body: some View {
        Form {
            if let battery { batterySection(battery) }
            wfhSection
            if isShown("mac-rescue", active: rescue.runningAction != nil) {
                rescueSection
            }
            if isShown("mac-optimize", active: optimize.runningAction != nil || optimize.isScanningAgents) {
                optimizeSection
            }
            ForEach(ports) { port in
                Section { PortRows(port: port) }
            }
            if !devices.isEmpty {
                Section("USB Devices") {
                    ForEach(devices) { device in
                        CenteredRow(title: LocalizedStringKey(stringLiteral: device.name), detail: Text(verbatim: device.maker ?? "")) {
                            if let speed = device.speed { Text(verbatim: Self.speed(speed)).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)  // the window's scroll view scrolls
        .sheet(isPresented: $showingMoleTools) { MoleToolsView() }
        .sheet(isPresented: $showingModulePicker) { ModulePickerView() }
        .sheet(isPresented: $showingFamilyMode) { FamilyModeView() }
        .sheet(isPresented: $showingCommandPalette) {
            CommandPaletteView { toolID in
                openPaletteTool(toolID)
            }
        }
        .sheet(isPresented: $showingMiniCalendar) { MiniCalendarView() }
        .sheet(isPresented: $showingScreenshotAnnotator) { ScreenshotAnnotatorView() }
        .sheet(isPresented: $showingPrivateTranslate) { PrivateTranslateView() }
        .sheet(isPresented: $showingMeetingMode) { MeetingModeView() }
        .sheet(isPresented: $showingGameFPSOverlay) { GameFPSOverlayView() }
        .sheet(isPresented: $showingTypeSwap) { TypeSwapView() }
        .sheet(isPresented: $showingDisplayDownscale) { DisplayDownscaleView().environmentObject(displayManager) }
        .sheet(isPresented: $showingAudioRouter) { AudioRouterView() }
        .sheet(isPresented: $showingGoonMode) { GoonModeView() }
        .onAppear {
            guard konamiMonitor == nil else { return }
            konamiMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                var tracker = konamiTracker
                let matched = tracker.feed(keyCode: event.keyCode)
                konamiTracker = tracker
                if matched {
                    showingGoonMode = true
                }
                return event
            }
        }
        .onDisappear {
            if let monitor = konamiMonitor {
                NSEvent.removeMonitor(monitor)
                konamiMonitor = nil
            }
        }
        .sheet(isPresented: $showingAutoCalculator) { AutoCalculatorView() }
        .sheet(isPresented: $showingShortcutCheatSheet) { ShortcutCheatSheetView() }
        .sheet(isPresented: $showingDNSPicker) { DNSPickerView() }
        .sheet(isPresented: $showingDiskAnalyzer) { DiskAnalyzerView() }
        .sheet(isPresented: $showingPrivacyHardening) { PrivacyHardeningView() }
        .sheet(isPresented: $showingFileInspector) { FileInspectorView() }
        .sheet(isPresented: $showingTerminalThemes) { TerminalThemeView() }
        .sheet(isPresented: $showingColorContrast) { ColorContrastView() }
        .sheet(isPresented: $showingBulkRenamer) { BulkRenamerView() }
        .sheet(isPresented: $showingArtifactPurger) { ArtifactPurgerView() }
        .sheet(isPresented: $showingInstallerSweeper) { InstallerSweeperView() }
        .task {
            while !Task.isCancelled {
                let now = await Task.detached { (PowerReader.battery(), PowerReader.ports(), PowerReader.usbDevices()) }.value
                battery = now.0
                if ports != now.1 { ports = now.1 }
                if devices != now.2 { devices = now.2 }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private var wfhSection: some View {
        Section {
            CenteredRow(title: "Build Your Navaja", detail: Text("\(moduleStore.enabledIDs.count) of \(FeatureCatalog.features.count) modules enabled. Disabled tools stay dormant.")) {
                Button("Open…") { showingModulePicker = true }
            }
            if isShown("cafe-mode", active: batteryMode.isActive),
               displayManager.displays.contains(where: { $0.isBuiltin }) || batteryMode.isActive {
                Toggle("Café / Flight Mode", isOn: Binding(
                    get: { batteryMode.isActive },
                    set: { batteryMode.setActive($0, displays: displayManager.displays) }
                ))
                if batteryMode.isActive {
                    Picker("Brightness Cap", selection: $batteryMode.targetPercent) {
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
            if isShown("mouse-wiggler", active: wiggler.isEnabled) {
                Toggle("Mouse Wiggler (Look Active)", isOn: $wiggler.isEnabled)
                if wiggler.isEnabled {
                    Picker("Nudge Every", selection: $wiggler.intervalSeconds) {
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
            if isShown("privacy-dim", active: privacyDim.isEnabled) {
                Toggle("Privacy Peek Dim", isOn: $privacyDim.isEnabled)
                if privacyDim.isEnabled {
                    LabeledContent("Tint Strength") {
                        Slider(value: $privacyDim.strength, in: 0.35...0.85)
                            .frame(width: 140)
                    }
                    ActionShortcutRow(label: "Privacy Dim Shortcut", action: .togglePrivacyDim)
                }
            }
            if isShown("keyboard-clean", active: keyboardClean.isLocked) {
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
            if isShown("break-timer", active: breakTimer.isRunning) {
                Toggle("Break / Focus Timer", isOn: $breakTimer.isRunning)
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
                    CenteredToggle(title: "Gentle Reminder", detail: Text("A warm glow for three seconds instead of a window. Waits during calls and full screen apps."), isOn: $breakTimer.isGentle)
                }
            }
            if isShown("disk-cleaner") {
                CenteredRow(title: "Apps & Cleanup", detail: Text("Visual uninstaller, leftover remnants, and safe cache cleaner")) {
                    Button("Open…") { showingMoleTools = true }
                }
            }
            if isShown("command-palette") {
                CenteredRow(title: "Command Palette", detail: Text("Offline launcher for tools, math, snippets, emoji & scratchpad")) {
                    Button("Open…") { showingCommandPalette = true }
                }
            }
            if isShown("mini-calendar") {
                CenteredRow(title: "Mini Calendar", detail: Text("Compact month grid with zero Calendar permissions")) {
                    Button("Open…") { showingMiniCalendar = true }
                }
            }
            if isShown("screenshot-annotate") {
                CenteredRow(title: "Screenshot & Annotate", detail: Text("Capture, draw arrows/highlights, solidly redact & copy offline")) {
                    Button("Open…") { showingScreenshotAnnotator = true }
                }
            }
            if isShown("private-translate") {
                CenteredRow(title: "Private Translate", detail: Text("100% on-device translation with zero cloud or history saved")) {
                    Button("Open…") { showingPrivateTranslate = true }
                }
            }
            if isShown("meeting-mode", active: meetingMode.isActive) {
                CenteredRow(title: "Meeting Mode", detail: Text(meetingMode.isActive ? "Active — click to end and restore every change" : "One-click call prep that snapshots and auto-reverts")) {
                    Button(meetingMode.isActive ? "Manage…" : "Open…") { showingMeetingMode = true }
                }
            }
            if isShown("game-fps-overlay", active: gameFPSOverlay.isEnabled) {
                CenteredRow(title: "Game FPS Overlay", detail: Text(GameFPSOverlayCore.statusSummary(isEnabled: gameFPSOverlay.isEnabled, corner: gameFPSOverlay.config.corner, minimalFPSOnly: gameFPSOverlay.config.minimalFPSOnly))) {
                    Button(gameFPSOverlay.isEnabled ? "Configure…" : "Open…") { showingGameFPSOverlay = true }
                }
            }
            if isShown("type-swap", active: typeSwap.isEnabled) {
                CenteredRow(title: "TypeSwap", detail: Text(TypeSwapCore.statusSummary(isEnabled: typeSwap.isEnabled, slotCount: typeSwap.slots.count, shortcutTitle: typeSwap.config.activeShortcutTitle))) {
                    Button(typeSwap.isEnabled ? "Configure…" : "Open…") { showingTypeSwap = true }
                }
            }
            if isShown("display-downscale", active: !mirroredMode.activePhysicalIDs.isEmpty) {
                CenteredRow(title: "Display Downscale", detail: Text(DisplayDownscaleCore.statusSummary(externalCount: displayManager.displays.filter { !$0.isBuiltin }.count, activeCount: mirroredMode.activePhysicalIDs.count))) {
                    Button(!mirroredMode.activePhysicalIDs.isEmpty ? "Configure…" : "Open…") { showingDisplayDownscale = true }
                }
            }
            if isShown("audio-router", active: audioRouter.config.alertsToBuiltIn || !audioRouter.config.routes.isEmpty) {
                CenteredRow(title: "Per-App Audio Output", detail: Text(AudioRouterCore.statusSummary(routeCount: audioRouter.config.routes.count, alertsToBuiltIn: audioRouter.config.alertsToBuiltIn))) {
                    Button(audioRouter.config.alertsToBuiltIn || !audioRouter.config.routes.isEmpty ? "Configure…" : "Open…") { showingAudioRouter = true }
                }
            }
            if isShown("auto-calculator") {
                CenteredRow(title: "Auto Calculator", detail: Text("Offline expression & pasted list-sum evaluator")) {
                    Button("Open…") { showingAutoCalculator = true }
                }
            }
            if isShown("shortcut-cheatsheet") {
                CenteredRow(title: "Shortcut Cheat Sheet", detail: Text("On-demand keyboard shortcut list for any running app")) {
                    Button("Open…") { showingShortcutCheatSheet = true }
                }
            }
            if isShown("keystroke-visualizer", active: keystrokeVisualizer.isEnabled) {
                Toggle("Keystroke Visualizer", isOn: $keystrokeVisualizer.isEnabled)
                if let keyStatus = keystrokeVisualizer.statusMessage {
                    Text(keyStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if isShown("dns-picker") {
                CenteredRow(title: "Private DNS", detail: Text("Cloudflare, Quad9, Canadian Shield, AdGuard, Mullvad, NextDNS & speed test")) {
                    Button("Open…") { showingDNSPicker = true }
                }
            }
            if isShown("family-dns", active: familyMode.isActive) {
                CenteredRow(
                    title: "Family & Kid Mode",
                    detail: Text(familyMode.isActive && familyMode.timerEnabled
                        ? "Active — \(FamilyModeCore.formatRemaining(familyMode.secondsRemaining)) remaining"
                        : "Tamper-resistant DNS profile, session timer, volume cap & parent PIN")
                ) {
                    Button("Open…") { showingFamilyMode = true }
                }
            }
            if isShown("disk-analyzer") {
                CenteredRow(title: "Disk Analyzer", detail: Text("On-demand folder size breakdown with zero background scanning")) {
                    Button("Open…") { showingDiskAnalyzer = true }
                }
            }
            if isShown("privacy-hardening") {
                CenteredRow(title: "Privacy Hardening", detail: Text("Reversible switches for Apple Ads, Look Up web calls & Siri analytics")) {
                    Button("Open…") { showingPrivacyHardening = true }
                }
            }
            if isShown("tracker-zapper") {
                CenteredRow(title: "Clean Copied URL", detail: Text("Strip utm_*, fbclid, gclid & tracking tags from clipboard")) {
                    Button("Clean") { trackerZapper.cleanClipboard() }
                }
                if let zapStatus = trackerZapper.lastStatus {
                    Text(zapStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if isShown("file-inspector") {
                CenteredRow(title: "File Signature & SHA-256", detail: Text("Inspect codesign, notarization, quarantine & checksum")) {
                    Button("Inspect…") { showingFileInspector = true }
                }
            }
            if isShown("terminal-themes") {
                CenteredRow(title: "Terminal Themes", detail: Text("Curated color schemes for Ghostty and Terminal.app")) {
                    Button("Open…") { showingTerminalThemes = true }
                }
            }
            if isShown("grayscale", active: grayscale.isEnabled), grayscale.isSupported {
                Toggle("Grayscale Focus Mode", isOn: Binding(
                    get: { grayscale.isEnabled },
                    set: { grayscale.setEnabled($0) }
                ))
            }
            if isShown("color-contrast") {
                CenteredRow(title: "Color Contrast Checker", detail: Text("WCAG AA/AAA ratio check with screen eyedropper")) {
                    Button("Open…") { showingColorContrast = true }
                }
            }
            if isShown("bulk-renamer") {
                CenteredRow(title: "Bulk File Renamer", detail: Text("Find/replace, prefix/suffix & numbering with live preview")) {
                    Button("Open…") { showingBulkRenamer = true }
                }
            }
            if isShown("screen-cleaner", active: screenCleaner.isActive) {
                CenteredRow(title: "Screen Cleaner Mode", detail: Text("Matte black wipe overlay across all displays (Esc or double-click to exit)")) {
                    Button(screenCleaner.isActive ? "Stop" : "Start") {
                        screenCleaner.toggle()
                    }
                }
            }
            if isShown("artifact-purger") {
                CenteredRow(title: "Project Artifact Purger", detail: Text("Find stale node_modules, target, .build, .venv & DerivedData")) {
                    Button("Open…") { showingArtifactPurger = true }
                }
            }
            if isShown("installer-sweeper") {
                CenteredRow(title: "Leftover Installers", detail: Text("Find forgotten .dmg, .pkg, .iso & .xip files in Downloads/Desktop")) {
                    Button("Open…") { showingInstallerSweeper = true }
                }
            }
            AudioPriorityRows()
            TweakRows()
            QuickToolRows()
            if isShown("launchagent-watchdog", active: watchdog.isEnabled) {
                Toggle("LaunchAgent Watchdog", isOn: $watchdog.isEnabled)
                if watchdog.isEnabled {
                    HStack {
                        if let msg = watchdog.statusMessage {
                            Text(msg).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Accept Baseline") { watchdog.acceptCurrentAsBaseline() }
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
            if isShown("mic-monitor", active: micMonitor.isEnabled) {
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
            if isShown("clickguard", active: clickguard.isEnabled) {
                Toggle("Clickguard (Mouse Bounce Fix)", isOn: $clickguard.isEnabled)
                if clickguard.isEnabled {
                    Stepper("Debounce: \(clickguard.debounceMs) ms", value: $clickguard.debounceMs, in: 20...150, step: 5)
                        .font(.caption.monospacedDigit())
                    if clickguard.blockedCount > 0 {
                        Text("Filtered \(clickguard.blockedCount) phantom click\(clickguard.blockedCount == 1 ? "" : "s").")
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
        } header: {
            Text("Tools & Modules")
        } footer: {
            Text("Only enabled modules appear here. Active tools always remain visible so you can stop them.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var rescueSection: some View {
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
            Text("Safe one-click resets that never ask for your password and run zero code until clicked.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var optimizeSection: some View {
        Section {
            ForEach(MacOptimizeService.Action.allCases) { action in
                CenteredRow(title: LocalizedStringKey(stringLiteral: action.title), detail: Text(verbatim: action.detail)) {
                    Button(optimize.runningAction == action ? "Running…" : "Run") {
                        optimize.run(action)
                    }
                    .disabled(optimize.runningAction != nil)
                }
            }
            CenteredRow(title: "User LaunchAgents", detail: Text("Inspect login items in ~/Library/LaunchAgents")) {
                Button(optimize.isScanningAgents ? "Scanning…" : "Inspect…") {
                    optimize.scanUserLaunchAgents()
                    showingLaunchAgents = true
                }
                .disabled(optimize.isScanningAgents)
            }
            .popover(isPresented: $showingLaunchAgents) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("User LaunchAgents")
                        .font(.headline)
                    if optimize.isScanningAgents {
                        ProgressView()
                            .controlSize(.small)
                    } else if optimize.launchAgents.isEmpty {
                        Text("No .plist files found in ~/Library/LaunchAgents.")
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
                        .frame(maxHeight: 220)
                    }
                }
                .padding(12)
                .frame(width: 320)
            }
            if let message = optimize.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Optimize")
        } footer: {
            Text("On-demand maintenance with zero sudo and zero background cost. Nothing is deleted automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func batterySection(_ battery: BatteryInfo) -> some View {
        Section("Battery") {
            CenteredRow(title: "Charge", detail: Self.state(battery)) {
                Text(verbatim: "\(battery.percent)%").monospacedDigit()
            }
            if battery.isPluggedIn {
                if battery.adapterName != nil || battery.adapterWatts != nil {
                    LabeledContent("Charger") {
                        Text(verbatim: [battery.adapterName, battery.adapterWatts.map { "\($0) W" }].compactMap { $0 }.joined(separator: ", "))
                    }
                }
                if let volts = battery.adapterVolts, let amps = battery.adapterAmps {
                    LabeledContent("Charging At") { Text(verbatim: Self.volts(volts) + ", " + Self.amps(amps)) }
                }
                if let input = battery.inputWatts { LabeledContent("Power Coming In") { Text(verbatim: Self.watts(input)) } }
            }
            LabeledContent(battery.watts >= 0 ? "Into the Battery" : "Out of the Battery") { Text(verbatim: Self.watts(abs(battery.watts))) }
            if let system = battery.systemWatts { LabeledContent("Used by the Mac") { Text(verbatim: Self.watts(system)) } }
            LabeledContent("Battery Voltage") { Text(verbatim: Self.volts(battery.volts)) }
            if let health = battery.health {
                CenteredRow(title: "Health", detail: Text("How much it still holds, compared with new")) {
                    Text(health, format: .percent.precision(.fractionLength(0)))
                }
            }
            LabeledContent("Cycles") { Text(verbatim: "\(battery.cycles)") }
            if let celsius = battery.celsius {
                LabeledContent("Temperature") { Text(Measurement(value: celsius, unit: UnitTemperature.celsius), format: .measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(0)))) }
            }
        }
        .monospacedDigit()
    }

    static func state(_ battery: BatteryInfo) -> Text {
        let time = battery.minutesLeft.map { Duration.seconds($0 * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) }
        if battery.isCharging { return time.map { Text("Charging, \($0) until full") } ?? Text("Charging") }
        if battery.isPluggedIn { return Text("Plugged in, not charging") }
        return time.map { Text("On battery, \($0) left") } ?? Text("On battery")
    }

    static func watts(_ value: Double) -> String { String(format: "%.1f W", value) }
    static func volts(_ value: Double) -> String { String(format: "%.1f V", value) }
    static func amps(_ value: Double) -> String { String(format: "%.1f A", value) }
    static func speed(_ bits: UInt64) -> String {
        let mega = Double(bits) / 1_000_000
        return mega >= 1000 ? String(format: "%g Gb/s", mega / 1000) : String(format: "%g Mb/s", mega)
    }

    private func isShown(_ id: String, active: Bool = false) -> Bool {
        active || moduleStore.isEnabled(id)
    }

    private func openPaletteTool(_ id: String) {
        switch id {
        case "auto-calculator": showingAutoCalculator = true
        case "shortcut-cheatsheet": showingShortcutCheatSheet = true
        case "mini-calendar": showingMiniCalendar = true
        case "screenshot-annotate": showingScreenshotAnnotator = true
        case "private-translate": showingPrivateTranslate = true
        case "meeting-mode": showingMeetingMode = true
        case "game-fps-overlay": showingGameFPSOverlay = true
        case "type-swap": showingTypeSwap = true
        case "display-downscale": showingDisplayDownscale = true
        case "audio-router": showingAudioRouter = true
        case "boss-mode": BossKeyService.shared.toggle()
        case "goon-mode": showingGoonMode = true
        case "module-picker": showingModulePicker = true
        case "dns-picker": showingDNSPicker = true
        case "family-dns": showingFamilyMode = true
        case "privacy-hardening": showingPrivacyHardening = true
        case "tracker-zapper": trackerZapper.cleanClipboard()
        case "disk-analyzer": showingDiskAnalyzer = true
        case "file-inspector": showingFileInspector = true
        case "terminal-themes": showingTerminalThemes = true
        case "color-contrast": showingColorContrast = true
        case "bulk-renamer": showingBulkRenamer = true
        case "screen-cleaner": screenCleaner.toggle()
        case "artifact-purger": showingArtifactPurger = true
        case "installer-sweeper": showingInstallerSweeper = true
        case "mole-tools": showingMoleTools = true
        case "plain-paste": PlainPasteService.shared.stripClipboard()
        case "text-extractor": TextExtractorService.shared.extract()
        case "pointer-tools": PointerToolsService.shared.findPointer()
        case "click-rings": ClickRingsService.shared.isEnabled.toggle()
        case "eject-drives": QuickTogglesService.shared.ejectDrives()
        case "file-usage", "image-converter", "security-check", "hardware-log", "display-advice":
            moduleStore.setEnabled(true, for: id)  // its window hangs on its row
            Task {
                // The palette's own sheet has to close first.
                try? await Task.sleep(for: .milliseconds(400))
                QuickToolsWindow.shared.open = QuickToolsWindow.Tool(rawValue: id)
            }
        default: break
        }
    }
}

struct PortRows: View {
    let port: PortInfo

    var body: some View {
        CenteredRow(title: LocalizedStringKey(stringLiteral: port.name), detail: Text(summary)) {
            Circle().fill(port.isConnected ? Color.green : Color.secondary.opacity(0.35)).frame(width: 8, height: 8)
                .accessibilityHidden(true)
        }
        if let use = port.inUse {
            LabeledContent("Charging At") {
                Text(verbatim: AdvancedPowerTab.volts(Double(use.millivolts) / 1000) + ", up to \(use.watts) W").monospacedDigit()
            }
        }
        if !port.offered.isEmpty {
            LabeledContent("Charger Offers") {
                Text(verbatim: port.offered.map { String(format: "%g V", Double($0.millivolts) / 1000) + " \($0.watts) W" }
                    .joined(separator: "  ")).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        if let cable = port.cable {
            CenteredRow(title: "Cable", detail: Text(Self.speed(cable.speed))) {
                Text(verbatim: "\(cable.watts) W").monospacedDigit()
            }
        } else if !port.offered.isEmpty, port.name != "MagSafe" {
            CenteredRow(title: "Cable", detail: Text("No chip to read. Such cables carry up to 60 W.")) { EmptyView() }
        }
        if let limit = port.limitedByCable {
            Label("This cable carries \(limit.cable) W. The charger can give \(limit.charger) W.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    private var summary: LocalizedStringKey {
        guard port.isConnected else { return "Nothing connected" }
        let active = port.transports
        if active.contains("CIO") { return "Connected with Thunderbolt or USB4" }
        if active.contains("DisplayPort") { return "Connected to a display" }
        if active.contains("USB3") { return "Connected with USB 3" }
        if port.inUse != nil { return "Charging" }
        if active.contains("USB2") { return "Connected with USB 2" }
        return "Connected"
    }

    private static func speed(_ speed: CableInfo.Speed) -> LocalizedStringKey {
        switch speed {
        case .usb2: "Made for charging: USB 2, 480 Mb/s"
        case .gen1: "USB 3, 5 Gb/s"
        case .gen2: "USB 3, 10 Gb/s"
        case .usb4: "USB4 or Thunderbolt, up to 40 Gb/s"
        case .usb4v2: "USB4 or Thunderbolt 5, up to 80 Gb/s"
        }
    }
}
