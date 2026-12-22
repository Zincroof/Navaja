import CoreGraphics
import Foundation

/// Which window the pointer rests on, for Focus Follows Mouse.
enum FocusFollowsCore {
    struct Window: Equatable {
        let id: CGWindowID, pid: pid_t, layer: Int
        let frame: CGRect
    }

    /// `windows` go from front to back, `screen` is the display under the pointer. Nil when nothing should
    /// change: an open menu, the menu bar or a panel under the pointer, or a window of this app.
    static func target(at point: CGPoint, in windows: [Window], own: pid_t, screen: CGRect) -> Window? {
        // Bringing a window forward would close the menu.
        guard !windows.contains(where: { $0.layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) && $0.pid != own }) else { return nil }
        // Layers over the whole screen let the pointer through: this app's dimming, and the Dock's own window,
        // which is far larger than the Dock. The caller checks what is really there.
        let hit = windows.first { $0.frame.contains(point) && !($0.layer != 0 && ($0.pid == own || $0.frame.contains(screen))) }
        guard let hit, hit.layer == 0, hit.pid != own else { return nil }
        return hit
    }
}
