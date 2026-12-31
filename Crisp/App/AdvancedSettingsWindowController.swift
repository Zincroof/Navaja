import AppKit
import Combine
import SwiftUI

/// One page of the settings window. Raw values are saved and used as links.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, tools, displays, presets, dayNight, virtualDisplays, windows, spaces, menuBar, notch, sound, keyboard, mouse
    case clipboard, capture, files, everyday, power, system, cleanup, privacy, permissions, about

    var id: String { rawValue }

    static var groups: [(title: LocalizedStringKey?, pages: [SettingsPage])] { [
        (nil, [.general, .tools]),
        ("Displays", [.displays, .presets, .dayNight, .virtualDisplays]),
        ("Windows & Menu Bar", [.windows, .spaces, .menuBar, .notch]),
        ("Sound & Input", [.sound, .keyboard, .mouse]),
        ("Tools", [.clipboard, .capture, .files, .everyday]),
        ("This Mac", [.power, .system, .cleanup, .privacy, .permissions]),
        (nil, [.about])
    ] }

    /// The name in the user's language.
    var name: String {
        switch self {
        case .general: String(localized: "General")
        case .tools: String(localized: "All Tools")
        case .displays: String(localized: "Displays")
        case .presets: String(localized: "Presets & Layout")
        case .dayNight: String(localized: "Day & Night")
        case .virtualDisplays: String(localized: "Virtual Displays")
        case .spaces: String(localized: "Spaces")
        case .windows: String(localized: "Windows")
        case .menuBar: String(localized: "Menu Bar")
        case .notch: String(localized: "Notch")
        case .sound: String(localized: "Sound")
        case .keyboard: String(localized: "Keyboard")
        case .mouse: String(localized: "Mouse")
        case .clipboard: String(localized: "Clipboard & Text")
        case .capture: String(localized: "Screenshots & Color")
        case .files: String(localized: "Files")
        case .everyday: String(localized: "Everyday")
        case .power: String(localized: "Power & Cables")
        case .system: String(localized: "System")
        case .cleanup: String(localized: "Cleanup & Repair")
        case .privacy: String(localized: "Privacy & Security")
        case .permissions: String(localized: "Permissions")
        case .about: String(localized: "About")
        }
    }

    var title: LocalizedStringKey { LocalizedStringKey(name) }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .tools: "square.grid.2x2.fill"
        case .clipboard: "clipboard.fill"
        case .capture: "camera.viewfinder"
        case .files: "folder.fill"
        case .everyday: "wrench.and.screwdriver.fill"
        case .cleanup: "sparkles"
        case .privacy: "hand.raised.fill"
        case .permissions: "checkmark.shield.fill"
        case .displays: "display"
        case .presets: "slider.horizontal.3"
        case .dayNight: "moon.stars.fill"
        case .virtualDisplays: "display.2"
        case .spaces: "rectangle.on.rectangle"
        case .windows: "macwindow"
        case .menuBar: "menubar.rectangle"
        case .notch: "rectangle.topthird.inset.filled"
        case .sound: "speaker.wave.3.fill"
        case .keyboard: "keyboard.fill"
        case .mouse: "computermouse.fill"
        case .power: "bolt.fill"
        case .system: "gauge.with.dots.needle.50percent"
        case .about: "info"
        }
    }

    var color: Color {
        switch self {
        case .general, .about, .keyboard, .mouse, .menuBar, .notch: .gray
        case .displays, .presets, .windows, .privacy, .permissions, .files: .blue
        case .tools: .indigo
        case .clipboard, .cleanup: .teal
        case .capture: .pink
        case .everyday: .orange
        case .dayNight: .indigo
        case .virtualDisplays: .teal
        case .spaces: .purple
        case .power: .green
        case .sound: .pink
        case .system: .orange
        }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    static let lastPageKey = "crisp.settingsPage"
    @Published var page = UserDefaults.standard.string(forKey: lastPageKey).flatMap(SettingsPage.init) ?? .general {
        didSet { UserDefaults.standard.set(page.rawValue, forKey: Self.lastPageKey) }
    }
}

/// The settings window, laid out like System Settings: pages in a sidebar, one page beside it.
/// AppKit owns the window, SwiftUI draws it. The SwiftUI Settings scene is not used: it opens
/// only from a view inside a scene, and the panel's views have none
/// (docs/best-practice/settings-window.md).
@MainActor
final class AdvancedSettingsWindowController: NSWindowController, NSWindowDelegate {
    private let displayManager: DisplayManager
    private let navigation = SettingsNavigation()

    init(displayManager: DisplayManager) {
        self.displayManager = displayManager
        super.init(window: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Opens on `page`, or on the last one.
    func show(page: SettingsPage? = nil) {
        if window == nil { window = makeWindow() }
        if let page { navigation.page = page }
        // A Dock icon and a Cmd-Tab entry while the window is open (Didrik, 2026-11-18): an
        // accessory app's window behind other apps could not be found again.
        NSApp.setActivationPolicy(.regular)
        // Cmd-, from the nonactivating panel has no click activation token, so plain
        // activate() leaves this window behind the previous app; ignoringOtherApps
        // is the documented next step (docs/best-practice/settings-window.md).
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        // With keyboard navigation on, AppKit would ring the first switch at once.
        window?.makeFirstResponder(nil)
    }

    var isInFront: Bool { NSApp.isActive && window?.isVisible == true && window?.isMiniaturized == false }

    private func makeWindow() -> NSWindow {
        let host = NSHostingController(rootView: SettingsWindowView(navigation: navigation)
            .environmentObject(displayManager))
        host.sizingOptions = [.minSize]
        let window = AdvancedSettingsWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = String(localized: String.LocalizationValue(navigation.page.name))
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        // fullScreenAuxiliary: the panel needed it to show over a full-screen app.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        window.setContentSize(NSSize(width: 860, height: 720))
        let name = "AllInOneSettings"
        if !window.setFrameUsingName(name) { window.center() }
        window.setFrameAutosaveName(name)
        return window
    }

    func windowWillClose(_ notification: Notification) {
        // A recording in this window must not leave every hotkey suspended.
        NotificationCenter.default.post(name: .crispStopShortcutRecording, object: nil)
        NSApp.setActivationPolicy(.accessory)
        // Pages that read live values stop with the window.
        window?.contentViewController = nil
        window?.delegate = nil
        window = nil
    }
}

struct SettingsWindowView: View {
    @ObservedObject var navigation: SettingsNavigation
    @EnvironmentObject private var displayManager: DisplayManager

    @ObservedObject private var tools = ToolWindow.shared
    @ObservedObject private var modules = ModuleStore.shared
    @State private var query = ""
    @State private var konamiTracker = GoonModeCore.KonamiTracker()
    @State private var konamiMonitor: Any?

    private func isShown(_ page: SettingsPage) -> Bool {
        // The Displays page is there only while it has a display to list.
        if page == .displays { return !advancedSettingsDisplays(displayManager.displays).isEmpty }
        guard ToolPlaces.toolPages.contains(page.rawValue) else { return true }
        return ToolPlaces.tools(on: page.rawValue).contains { ToolRow.isAvailable($0) && ToolSection.isOn($0, modules) }
    }

    private var page: SettingsPage { isShown(navigation.page) ? navigation.page : .general }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: Binding(get: { page }, set: { navigation.page = $0 })) {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    ForEach(SettingsPage.groups.indices, id: \.self) { index in
                        let group = SettingsPage.groups[index], pages = group.pages.filter(isShown)
                        if !pages.isEmpty {
                            Section {
                                ForEach(pages) { page in
                                    Label { Text(page.title) } icon: { SettingsPageIcon(page: page) }.tag(page)
                                }
                            } header: {
                                if let title = group.title { Text(title) }
                            }
                        }
                    }
                } else {
                    results
                }
            }
            .searchable(text: $query, placement: .sidebar, prompt: "Search")
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(220)  // last: a modifier after it undoes it
        } detail: {
            ScrollView {
                content
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(page)  // each page starts at its top
            .navigationTitle(Text(page.title))
        }
        .frame(minWidth: 770, minHeight: 440)
        .sheet(item: $tools.tool) { tool in
            ToolSheet(id: tool.id) { run($0) }.environmentObject(displayManager)
        }
        .onAppear(perform: listen)
        .onDisappear {
            if let konamiMonitor { NSEvent.removeMonitor(konamiMonitor) }
            konamiMonitor = nil
        }
    }

    // MARK: Search

    @ViewBuilder private var results: some View {
        let pages = SettingsPage.allCases.filter {
            isShown($0) && String(localized: String.LocalizationValue($0.name)).localizedCaseInsensitiveContains(query.trimmingCharacters(in: .whitespaces))
        }
        let found = ToolPlaces.search(query)
        ForEach(pages) { page in
            Button { go(to: page) } label: {
                Label { Text(page.title) } icon: { SettingsPageIcon(page: page) }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        ForEach(found) { tool in
            if let page = ToolPlaces.page(of: tool.id).flatMap(SettingsPage.init) {
                Button { show(tool.id) } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(LocalizedStringKey(tool.name)).lineLimit(1)
                            Group {
                                if isReady(tool.id) { Text(page.title) } else { Text("Off. Click to turn on.") }
                            }
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    } icon: { SettingsPageIcon(page: page) }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tool.summary)
            }
        }
        if pages.isEmpty, found.isEmpty { Text("No results").foregroundStyle(.secondary) }
    }

    private func isReady(_ tool: String) -> Bool { ToolPlaces.alwaysShown.contains(tool) || ToolSection.isOn(tool, modules) }

    private func go(to page: SettingsPage) {
        query = ""
        navigation.page = page
    }

    /// Its page, with the tool on it.
    private func show(_ tool: String) {
        guard let page = ToolPlaces.page(of: tool).flatMap(SettingsPage.init) else { return }
        if !isReady(tool) { modules.setEnabled(true, for: tool) }
        go(to: page)
        tools.point(at: tool)
    }

    // MARK: Command palette

    /// Chosen in the command palette. Most open a window, a few act at once.
    private func run(_ id: String) {
        switch id {
        case "module-picker": navigation.page = .tools
        case "boss-mode": BossKeyService.shared.toggle()
        case "tracker-zapper": TrackerZapperService.shared.cleanClipboard()
        case "screen-cleaner": ScreenCleanerService.shared.toggle()
        case "plain-paste": PlainPasteService.shared.stripClipboard()
        case "text-extractor": TextExtractorService.shared.extract()
        case "pointer-tools": PointerToolsService.shared.findPointer()
        case "click-rings": ClickRingsService.shared.isEnabled.toggle()
        case "camera-mirror": CameraMirrorService.shared.toggle()
        case "eject-drives": QuickTogglesService.shared.ejectDrives()
        case "permissions": navigation.page = .permissions
        case "toggle-low-power": QuickTogglesService.shared.setLowPowerMode(!QuickTogglesService.shared.lowPowerModeEnabled)
        case "empty-trash": confirmEmptyTrash()
        case _ where !CommandPaletteEngine.builtInTools.contains { $0.id == id } && ToolPlaces.page(of: id) != nil: show(id)
        default:
            Task {
                // The palette's own window has to close first.
                try? await Task.sleep(for: .milliseconds(400))
                tools.open(id == "mole-tools" ? "disk-cleaner" : id)
            }
        }
    }

    private func confirmEmptyTrash() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Permanently delete the items in the Trash?")
        alert.informativeText = String(localized: "This can't be undone.")
        alert.addButton(withTitle: String(localized: "Empty Trash")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        if alert.runModal() == .alertFirstButtonReturn { QuickTogglesService.shared.emptyTrash() }
    }

    private func listen() {
        guard konamiMonitor == nil else { return }
        konamiMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            var tracker = konamiTracker
            let matched = tracker.feed(keyCode: event.keyCode)
            konamiTracker = tracker
            if matched { tools.open("goon-mode") }
            return event
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .general: AdvancedGeneralTab()
        case .tools: AllToolsPage(show: show)
        case .clipboard, .capture, .files, .everyday, .cleanup, .privacy: ToolPage(page: page)
        case .displays: AdvancedDisplaysTab()
        case .presets: AdvancedPresetsTab()
        case .dayNight: AdvancedDayNightTab()
        case .virtualDisplays: AdvancedVirtualDisplaysTab()
        case .spaces: AdvancedSpacesTab()
        case .windows: AdvancedWindowsTab()
        case .menuBar: AdvancedMenuBarTab()
        case .notch: AdvancedNotchTab()
        case .sound: AdvancedSoundTab()
        case .keyboard: AdvancedKeyboardTab()
        case .mouse: AdvancedMouseTab()
        case .power: AdvancedPowerTab()
        case .system: AdvancedSystemTab()
        case .permissions: PermissionsView()
        case .about: AdvancedAboutTab()
        }
    }
}

/// System Settings' sidebar icon: a white symbol on a small coloured tile.
private struct SettingsPageIcon: View {
    let page: SettingsPage

    var body: some View {
        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
            .fill(page.color.gradient)
            .frame(width: 20, height: 20)
            .overlay {
                Image(systemName: page.symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
            }
    }
}

/// Closes on Cmd-W itself (an accessory app's stock menu is not known to carry a Close
/// item) and on Esc. A shortcut recording takes Esc first, to cancel the recording.
private final class AdvancedSettingsWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        performClose(nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension AppDelegate {
    /// Crisp opened again from Finder, Spotlight or the Dock while running (#345):
    /// with the menu bar icon hidden, this is the only way back in. The flag is
    /// always true, since the closed panel stays ordered in at alpha 0.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openAdvancedSettings()
        return false
    }
}
