import AppKit
import Combine
import SwiftUI

/// One page of the settings window. Raw values are saved and used as links.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, displays, presets, dayNight, virtualDisplays, spaces, windows, menuBar, notch, sound, keyboard, mouse, power, system, about

    var id: String { rawValue }

    static let groups: [[SettingsPage]] = [
        [.general],
        [.displays, .presets, .dayNight, .virtualDisplays],
        [.windows, .spaces, .menuBar, .notch],
        [.sound, .keyboard, .mouse],
        [.power, .system],
        [.about]
    ]

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .displays: "Displays"
        case .presets: "Presets & Layout"
        case .dayNight: "Day & Night"
        case .virtualDisplays: "Virtual Displays"
        case .spaces: "Spaces"
        case .windows: "Windows"
        case .menuBar: "Menu Bar"
        case .notch: "Notch"
        case .sound: "Sound"
        case .keyboard: "Keyboard"
        case .mouse: "Mouse"
        case .power: "Power & Cables"
        case .system: "System"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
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
        case .displays, .presets, .windows: .blue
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

    private func makeWindow() -> NSWindow {
        let host = NSHostingController(rootView: SettingsWindowView(navigation: navigation)
            .environmentObject(displayManager))
        host.sizingOptions = [.minSize]
        let window = AdvancedSettingsWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = String(localized: "Settings")
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        // fullScreenAuxiliary: the panel needed it to show over a full-screen app.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        window.setContentSize(NSSize(width: 820, height: 640))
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

    private func isShown(_ page: SettingsPage) -> Bool {
        // The Displays page is there only while it has a display to list.
        page != .displays || !advancedSettingsDisplays(displayManager.displays).isEmpty
    }

    private var page: SettingsPage { isShown(navigation.page) ? navigation.page : .general }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: Binding(get: { page }, set: { navigation.page = $0 })) {
                ForEach(SettingsPage.groups.indices, id: \.self) { index in
                    Section {
                        ForEach(SettingsPage.groups[index].filter(isShown)) { page in
                            Label { Text(page.title) } icon: { SettingsPageIcon(page: page) }.tag(page)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(210)
            .toolbar(removing: .sidebarToggle)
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
        .frame(minWidth: 760, minHeight: 440)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .general: AdvancedGeneralTab()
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
