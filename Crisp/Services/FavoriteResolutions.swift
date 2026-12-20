import AppKit

/// Resolutions marked with a star, per display.
@MainActor
final class FavoriteResolutions: ObservableObject {
    static let shared = FavoriteResolutions()
    private static let key = "crisp.favoriteResolutions"

    @Published private var saved = UserDefaults.standard.dictionary(forKey: key) as? [String: [String]] ?? [:]
    /// Switches for the shortcut; kept while its switch runs.
    private var controller: DisplayModeController?

    private init() {}

    func ids(for display: DisplayInfo) -> Set<String> { Set(saved[display.displayUUID] ?? []) }

    func toggle(_ group: ResolutionGroup, for display: DisplayInfo) {
        var ids = ids(for: display)
        if ids.remove(group.id) == nil { ids.insert(group.id) }
        saved[display.displayUUID] = ids.isEmpty ? nil : ids.sorted()
        UserDefaults.standard.set(saved, forKey: Self.key)
    }

    func switchToNext(on display: DisplayInfo) {
        guard let manager = PhysicalDisplayToggleService.shared.displayManager else { return NSSound.beep() }
        let controller = controller?.display === display ? controller! : DisplayModeController(display: display, displayManager: manager)
        self.controller = controller
        let groups = controller.resolutionGroups
        guard let id = FavoriteOrder.next(after: controller.currentGroup?.id, favorites: ids(for: display), in: groups.map(\.id)),
              let group = groups.first(where: { $0.id == id }) else { return NSSound.beep() }
        controller.selectResolution(group)
    }
}
