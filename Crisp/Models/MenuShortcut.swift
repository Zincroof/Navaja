import Foundation

/// The keyboard shortcut of a menu item, as Accessibility describes it.
enum MenuShortcut {
    /// Nil when the item has none. Arrows and other special keys come as a key code, sometimes without a character.
    static func text(character: String?, keyCode: Int?, modifiers: Int) -> String? {
        var key = keyCode.flatMap { code in
            (0...127).contains(code) ? KeyboardShortcut.keyLabel(keyCode: UInt16(code), characters: nil) : nil
        } ?? ""
        if key.isEmpty, let character, let first = character.unicodeScalars.first {
            // Below the space are control characters, and F700 to F8FF are macOS's own numbers for keys.
            guard first.value > 32, !(0xF700...0xF8FF).contains(first.value) else { return nil }
            key = character.uppercased()
        }
        guard !key.isEmpty else { return nil }
        var text = ""
        if modifiers & 0x10 != 0 { text += "🌐" }
        if modifiers & 0x04 != 0 { text += "⌃" }
        if modifiers & 0x02 != 0 { text += "⌥" }
        if modifiers & 0x01 != 0 { text += "⇧" }
        if modifiers & 0x08 == 0 { text += "⌘" }
        return text + key
    }

    /// Whether a menu item was chosen with the pointer: a click just ended, and no key was pressed since.
    static func isClicked(sinceClick: Double, sinceKey: Double) -> Bool { sinceClick < 0.8 && sinceClick < sinceKey }
}
