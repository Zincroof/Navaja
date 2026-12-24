import Foundation

/// Pure Foundation logic for TypeSwap — MRU tracking and cycling across active text-input spaces.
enum TypeSwapCore {
    struct InputSlot: Equatable, Identifiable, Sendable {
        let id: String
        let pid: Int32
        let bundleID: String
        let appName: String
        let windowTitle: String
        let windowID: UInt32?
        let role: String
        let isTerminal: Bool
        var lastFocusedAt: Date

        static func makeID(pid: Int32, windowID: UInt32?, windowTitle: String) -> String {
            if let windowID, windowID != 0 {
                return "\(pid)::win:\(windowID)"
            }
            return "\(pid)::title:\(windowTitle)"
        }
    }

    enum HotkeyPreset: String, CaseIterable, Codable, Identifiable, Sendable {
        case optionBacktick
        case controlOptionTab
        case controlBacktick
        case controlOptionSpace

        var id: String { rawValue }

        var title: String {
            switch self {
            case .optionBacktick: "⌥`"
            case .controlOptionTab: "⌃⌥Tab"
            case .controlBacktick: "⌃`"
            case .controlOptionSpace: "⌃⌥Space"
            }
        }

        /// Carbon virtual key code (HIToolbox kVK_* constants).
        var keyCode: UInt32 {
            switch self {
            case .optionBacktick, .controlBacktick: 50 // kVK_ANSI_Grave
            case .controlOptionTab: 48                  // kVK_Tab
            case .controlOptionSpace: 49                // kVK_Space
            }
        }

        /// Carbon modifier flags (optionKey=2048, controlKey=4096).
        var carbonModifiers: UInt32 {
            switch self {
            case .optionBacktick: 2048
            case .controlOptionTab, .controlOptionSpace: 2048 | 4096
            case .controlBacktick: 4096
            }
        }
    }

    struct Config: Codable, Equatable, Sendable {
        var includeTerminals: Bool = true
        var showHUD: Bool = true
        var maxSlots: Int = 8
        var cycleWindowSeconds: TimeInterval = 1.2
        var shortcut: HotkeyPreset = .optionBacktick
        var customKeyCode: UInt32?
        var customCarbonModifiers: UInt32?
        var customKeyLabel: String?
        var customKeyDisplay: String?

        var clampedMaxSlots: Int {
            min(max(maxSlots, 2), 16)
        }

        var activeKeyCode: UInt32 {
            customKeyCode ?? shortcut.keyCode
        }

        var activeCarbonModifiers: UInt32 {
            customCarbonModifiers ?? shortcut.carbonModifiers
        }

        var activeShortcutTitle: String {
            if let customKeyDisplay, customKeyCode != nil, customCarbonModifiers != nil {
                return customKeyDisplay
            }
            return shortcut.title
        }
    }

    static let textRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField"
    ]

    static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty",
        "io.alacritty",
        "org.alacritty",
        "co.zeit.hyper",
        "dev.warp.Warp-Stable",
        "com.github.wez.wezterm",
        "com.raphaelamorim.rio"
    ]

    static func isTextInputRole(_ role: String, subrole: String? = nil, editable: Bool = false) -> Bool {
        if subrole == "AXSecureTextField" {
            return false // never track password fields
        }
        if textRoles.contains(role) {
            return true
        }
        return editable
    }

    static func isTerminalBundleID(_ bundleID: String) -> Bool {
        terminalBundleIDs.contains(bundleID)
    }

    static func displayLabel(for slot: InputSlot) -> String {
        let trimmed = slot.windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.caseInsensitiveCompare(slot.appName) != .orderedSame else {
            return slot.appName
        }
        let maxLen = 40
        let shortTitle = trimmed.count > maxLen ? String(trimmed.prefix(maxLen - 1)) + "…" : trimmed
        return "\(slot.appName) — \(shortTitle)"
    }

    static func nextCycleIndex(currentIndex: Int?, count: Int, reverse: Bool = false) -> Int? {
        guard count > 0 else { return nil }
        guard let currentIndex else {
            return count > 1 ? 1 : 0
        }
        let normalized = ((currentIndex % count) + count) % count
        if reverse {
            return (normalized - 1 + count) % count
        }
        return (normalized + 1) % count
    }

    static func statusSummary(isEnabled: Bool, slotCount: Int, shortcutTitle: String) -> String {
        guard isEnabled else {
            return String(localized: "Jump between the text boxes you are typing in")
        }
        if slotCount == 0 {
            return String(localized: "On (\(shortcutTitle)). Click in a text box to add it.")
        }
        return slotCount == 1 ? String(localized: "On (\(shortcutTitle)). 1 text box ready.")
            : String(localized: "On (\(shortcutTitle)). \(slotCount) text boxes ready.")
    }

    struct MRUTracker: Equatable, Sendable {
        private(set) var slots: [InputSlot] = []

        mutating func record(_ slot: InputSlot, maxSlots: Int) {
            let limit = min(max(maxSlots, 2), 16)
            slots.removeAll { $0.id == slot.id }
            slots.insert(slot, at: 0)
            if slots.count > limit {
                slots = Array(slots.prefix(limit))
            }
        }

        mutating func remove(pid: Int32) {
            slots.removeAll { $0.pid == pid }
        }

        mutating func remove(id: String) {
            slots.removeAll { $0.id == id }
        }

        mutating func prune(runningPIDs: Set<Int32>) {
            slots.removeAll { !runningPIDs.contains($0.pid) }
        }

        mutating func clear() {
            slots.removeAll()
        }

        func available(includeTerminals: Bool, maxSlots: Int? = nil) -> [InputSlot] {
            let filtered = includeTerminals ? slots : slots.filter { !$0.isTerminal }
            if let maxSlots {
                return Array(filtered.prefix(max(maxSlots, 1)))
            }
            return filtered
        }
    }
}
