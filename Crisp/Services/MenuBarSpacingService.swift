import Foundation

/// Space Between Icons: a setting macOS has but does not show. Every app reads it when it opens, so nothing runs here.
@MainActor
final class MenuBarSpacingService: ObservableObject {
    static let shared = MenuBarSpacingService()
    private static let spacing = "NSStatusItemSpacing" as CFString, padding = "NSStatusItemSelectionPadding" as CFString

    @Published private(set) var current = MenuBarSpacing(points: read())
    @Published private(set) var hasChanged = false

    private init() {}

    private static func read() -> Int? {
        (CFPreferencesCopyValue(spacing, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) as? NSNumber)?.intValue
    }

    func refresh() {
        let now = MenuBarSpacing(points: Self.read())
        if now != current { current = now }
    }

    /// Standard removes the setting, so macOS is as it was.
    func set(_ new: MenuBarSpacing) {
        guard new != current else { return }
        let points = new == .standard ? nil : NSNumber(value: new.rawValue)
        // The highlight behind an open icon is a little narrower than its space.
        let highlight = new == .standard ? nil : NSNumber(value: max(2, new.rawValue - 2))
        CFPreferencesSetValue(Self.spacing, points, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSetValue(Self.padding, highlight, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        current = new
        hasChanged = true
    }
}
