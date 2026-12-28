import CoreGraphics
import Foundation

/// An icon shown inside the collapsible Second Menu Bar.
struct SecondaryMenuBarItem: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let isSystem: Bool
    let symbol: String?
    let systemSettingsURL: String?
}

/// Pure item-building and frame-layout logic for the collapsible Second Menu Bar.
enum SecondaryMenuBarCore {
    static let itemWidth: CGFloat = 34
    static let itemSpacing: CGFloat = 6
    static let horizontalPadding: CGFloat = 12
    static let topBarButtonWidth: CGFloat = 68
    static let barHeight: CGFloat = 38
    static let verticalGap: CGFloat = 6

    /// Builds the ordered list of items to show in the secondary bar:
    /// currently running hidden apps (alphabetical), followed by hidden system items (alphabetical).
    static func items(from hidden: [String: String], runningBundleIDs: Set<String>) -> [SecondaryMenuBarItem] {
        var apps: [SecondaryMenuBarItem] = []
        var system: [SecondaryMenuBarItem] = []

        for (id, name) in hidden {
            if id.hasPrefix("system:") {
                system.append(SecondaryMenuBarItem(
                    id: id,
                    name: name,
                    isSystem: true,
                    symbol: symbol(for: id),
                    systemSettingsURL: systemSettingsURL(for: id)
                ))
            } else if runningBundleIDs.contains(id) {
                apps.append(SecondaryMenuBarItem(
                    id: id,
                    name: name,
                    isSystem: false,
                    symbol: nil,
                    systemSettingsURL: nil
                ))
            }
        }

        apps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        system.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return apps + system
    }

    /// Computes a floating pill frame anchored below the menu bar, biased toward the right side
    /// where status items live, and clamped inside `visibleFrame`.
    static func panelFrame(
        itemCount: Int,
        screenFrame: CGRect,
        visibleFrame: CGRect,
        hasShowTopBarButton: Bool = true
    ) -> CGRect {
        let count = max(1, itemCount)
        let iconsWidth = CGFloat(count) * itemWidth + CGFloat(max(0, count - 1)) * itemSpacing
        let extra = hasShowTopBarButton ? (itemSpacing + 1 + itemSpacing + topBarButtonWidth) : 0
        let idealWidth = horizontalPadding * 2 + iconsWidth + extra
        let maxWidth = max(160, visibleFrame.width - 24)
        let width = min(maxWidth, max(120, idealWidth))

        // Right-aligned under the status-item area (16pt inset from right edge), clamped to visibleFrame.
        let desiredX = visibleFrame.maxX - width - 16
        let x = min(max(visibleFrame.minX + 12, desiredX), visibleFrame.maxX - width - 12)
        let y = visibleFrame.maxY - barHeight - verticalGap

        return CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: barHeight)
    }

    static func symbol(for systemID: String) -> String {
        switch systemID {
        case "system:0": "battery.100percent"
        case "system:1": "dot.radiowaves.left.and.right"
        case "system:3": "display"
        case "system:4": "keyboard"
        case "system:5": "speaker.wave.2.fill"
        case "system:6": "wifi"
        case "system:7": "rectangle.on.rectangle"
        default: "menubar.rectangle"
        }
    }

    static func systemSettingsURL(for systemID: String) -> String? {
        switch systemID {
        case "system:0": "x-apple.systempreferences:com.apple.Battery-Settings.extension"
        case "system:1": "x-apple.systempreferences:com.apple.BluetoothSettings"
        case "system:3": "x-apple.systempreferences:com.apple.Displays-Settings.extension"
        case "system:4": "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
        case "system:5": "x-apple.systempreferences:com.apple.Sound-Settings.extension"
        case "system:6": "x-apple.systempreferences:com.apple.wifi-settings-extension"
        case "system:7": "x-apple.systempreferences:com.apple.Displays-Settings.extension"
        default: nil
        }
    }
}
