import CoreGraphics
import Foundation

/// Which window the pointer rests on, for Focus Follows Mouse.
enum FocusFollowsCore {
    struct Window: Equatable {
        let id: CGWindowID, pid: pid_t, layer: Int
        let frame: CGRect
    }

    /// `windows` go from front to back. Nil when nothing should change: an open menu, the Dock or
    /// the menu bar under the pointer, or a window of this app.
    static func target(at point: CGPoint, in windows: [Window], own: pid_t) -> Window? {
        // Bringing a window forward would close the menu.
        guard !windows.contains(where: { $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) && $0.pid != own }) else { return nil }
        // This app's own layers over the screen, such as dimming, let the pointer through.
        let hit = windows.first { $0.frame.contains(point) && !($0.pid == own && $0.layer != 0) }
        guard let hit, hit.layer == 0, hit.pid != own else { return nil }
        return hit
    }
}
