import AppKit

/// Two macOS settings that decide how several monitors behave: "Displays have separate
/// Spaces" and when the menu bar hides. Written where System Settings writes them, and
/// only when the user changes one; nothing here runs on its own.
@MainActor
final class SpacesService: ObservableObject {
    static let shared = SpacesService()

    /// As saved. macOS reads it at login, so `activeSeparateSpaces` can differ until then.
    @Published private(set) var separateSpaces = true
    /// Whether macOS moves the Space used last to the front.
    @Published private(set) var reordersSpaces = true
    @Published private(set) var menuBar = MenuBarVisibility(onDesktop: true, inFullScreen: false)

    private static let spaces = "com.apple.spaces" as CFString
    private static let dock = "com.apple.dock" as CFString
    private static let controlCenter = "com.apple.controlcenter" as CFString

    private init() { refresh() }

    var activeSeparateSpaces: Bool { NSScreen.screensHaveSeparateSpaces }
    var needsLogOut: Bool { separateSpaces != activeSeparateSpaces }
    var setup: MultiDisplaySetup? { .matching(separateSpaces: separateSpaces, menuBar: menuBar) }

    /// System Settings may have changed them since.
    func refresh() {
        CFPreferencesAppSynchronize(Self.spaces)
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        separateSpaces = !(Self.bool("spans-displays", Self.spaces) ?? false)
        CFPreferencesAppSynchronize(Self.dock)
        reordersSpaces = Self.bool("mru-spaces", Self.dock) ?? true
        menuBar = MenuBarVisibility(
            onDesktop: !(Self.bool("_HIHideMenuBar", kCFPreferencesAnyApplication) ?? false),
            inFullScreen: Self.bool("AppleMenuBarVisibleInFullscreen", kCFPreferencesAnyApplication) ?? false)
    }

    func setSeparateSpaces(_ on: Bool) {
        CFPreferencesSetAppValue("spans-displays" as CFString, !on as CFBoolean, Self.spaces)
        refresh()
    }

    /// The Dock runs Spaces and reads this only when it starts, so it restarts for a moment.
    func setReordersSpaces(_ on: Bool) {
        CFPreferencesSetAppValue("mru-spaces" as CFString, on as CFBoolean, Self.dock)
        CFPreferencesAppSynchronize(Self.dock)
        refresh()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        try? process.run()
    }

    /// Takes effect at once: the notifications are the ones System Settings posts.
    func setMenuBar(_ value: MenuBarVisibility) {
        Self.setGlobal("_HIHideMenuBar", !value.onDesktop as CFBoolean)
        Self.setGlobal("AppleMenuBarVisibleInFullscreen", value.inFullScreen as CFBoolean)
        CFPreferencesSetAppValue("AutoHideMenuBarOption" as CFString, value.autoHideOption as CFNumber, Self.controlCenter)
        CFPreferencesAppSynchronize(Self.controlCenter)
        for name in ["AppleInterfaceMenuBarHidingChangedNotification",
                     "AppleInterfaceFullScreenMenuBarVisibilityChangedNotification"] {
            DistributedNotificationCenter.default().postNotificationName(
                .init(name), object: nil, userInfo: nil, deliverImmediately: true)
        }
        refresh()
    }

    func toggleMenuBarInFullScreen() {
        refresh()
        setMenuBar(MenuBarVisibility(onDesktop: menuBar.onDesktop, inFullScreen: !menuBar.inFullScreen))
    }

    func use(_ setup: MultiDisplaySetup) {
        if setup.separateSpaces != separateSpaces { setSeparateSpaces(setup.separateSpaces) }
        if setup.menuBar != menuBar { setMenuBar(setup.menuBar) }
    }

    private static func bool(_ key: String, _ domain: CFString) -> Bool? {
        (CFPreferencesCopyAppValue(key as CFString, domain) as? NSNumber)?.boolValue
    }

    /// CFPreferencesSetAppValue does not write the global domain.
    private static func setGlobal(_ key: String, _ value: CFPropertyList) {
        CFPreferencesSetValue(key as CFString, value, kCFPreferencesAnyApplication,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
}
