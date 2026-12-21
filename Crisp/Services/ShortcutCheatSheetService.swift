import AppKit
import ApplicationServices
import Combine
import Foundation

/// On-demand Accessibility menu bar shortcut reader (KeyClu-style).
/// Runs strictly when the user clicks Refresh/Open — zero timers, zero background cost.
@MainActor
final class ShortcutCheatSheetService: ObservableObject {
    static let shared = ShortcutCheatSheetService()

    struct ShortcutEntry: Identifiable, Hashable, Sendable {
        let id: String
        let menu: String
        let title: String
        let keys: String
    }

    @Published private(set) var appName: String = ""
    @Published private(set) var entries: [ShortcutEntry] = []
    @Published private(set) var statusMessage: String?

    private init() {}

    func refresh(targetApp: NSRunningApplication? = nil) {
        entries = []
        statusMessage = nil

        guard AXIsProcessTrusted() else {
            appName = ""
            statusMessage = "Grant Accessibility permission in System Settings to read menu shortcuts."
            return
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        let candidate: NSRunningApplication?
        if let targetApp, targetApp.processIdentifier != selfPID {
            candidate = targetApp
        } else if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != selfPID {
            candidate = front
        } else {
            candidate = NSWorkspace.shared.runningApplications.first {
                $0.activationPolicy == .regular && $0.processIdentifier != selfPID && !$0.isTerminated
            }
        }

        guard let app = candidate else {
            appName = ""
            statusMessage = "No other running app found."
            return
        }

        appName = app.localizedName ?? "App"
        let appElement = AXUIElementCreateApplication(app.processIdentifier)

        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBar = menuBarRef,
              CFGetTypeID(menuBar) == AXUIElementGetTypeID() else {
            statusMessage = "Could not read menus for \(appName)."
            return
        }

        var collected: [ShortcutEntry] = []
        var visited = 0
        let maxNodes = 800

        let topItems = children(of: menuBar as! AXUIElement)
        for topItem in topItems {
            let menuTitle = stringAttribute(kAXTitleAttribute as CFString, on: topItem) ?? "Menu"
            if menuTitle == "Apple" || menuTitle.isEmpty { continue }
            for submenu in children(of: topItem) {
                scanMenu(submenu, menuTitle: menuTitle, path: [], into: &collected, visited: &visited, maxNodes: maxNodes)
            }
        }

        entries = collected
        if collected.isEmpty {
            statusMessage = "No keyboard shortcuts exposed by \(appName)."
        }
    }

    private func scanMenu(
        _ element: AXUIElement,
        menuTitle: String,
        path: [String],
        into results: inout [ShortcutEntry],
        visited: inout Int,
        maxNodes: Int
    ) {
        guard visited < maxNodes else { return }
        for item in children(of: element) {
            visited += 1
            if visited >= maxNodes { return }

            let title = stringAttribute(kAXTitleAttribute as CFString, on: item) ?? ""
            if let keyChar = stringAttribute("AXMenuItemCmdChar" as CFString, on: item), !keyChar.isEmpty, !title.isEmpty {
                let modifiers = intAttribute("AXMenuItemCmdModifiers" as CFString, on: item) ?? 0
                let formatted = formatShortcut(key: keyChar, modifiers: modifiers)
                let label = (path + [title]).joined(separator: " › ")
                let entryID = "\(menuTitle)::\(label)::\(formatted)"
                results.append(ShortcutEntry(id: entryID, menu: menuTitle, title: label, keys: formatted))
            }

            let submenus = children(of: item)
            if !submenus.isEmpty, !title.isEmpty, path.count < 2 {
                for submenu in submenus {
                    scanMenu(submenu, menuTitle: menuTitle, path: path + [title], into: &results, visited: &visited, maxNodes: maxNodes)
                }
            }
        }
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &ref) == .success,
              let array = ref as? [AXUIElement] else {
            return []
        }
        return array
    }

    private func stringAttribute(_ attr: CFString, on element: AXUIElement) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &ref) == .success else { return nil }
        return ref as? String
    }

    private func intAttribute(_ attr: CFString, on element: AXUIElement) -> Int? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attr, &ref) == .success else { return nil }
        return (ref as? NSNumber)?.intValue
    }

    private func formatShortcut(key: String, modifiers: Int) -> String {
        // AXMenuItemCmdModifiers bitmask: 0x01 Shift, 0x02 Option, 0x04 Control, 0x08 No Command
        var parts = ""
        if modifiers & 0x04 != 0 { parts += "⌃" }
        if modifiers & 0x02 != 0 { parts += "⌥" }
        if modifiers & 0x01 != 0 { parts += "⇧" }
        if modifiers & 0x08 == 0 { parts += "⌘" }
        parts += key.uppercased()
        return parts
    }
}
