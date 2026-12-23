import XCTest

final class ShortcutListTests: XCTestCase {
    private func key(_ code: UInt32, _ modifiers: UInt32, _ label: String = "X") -> KeyboardShortcut {
        KeyboardShortcut(keyCode: code, carbonModifiers: modifiers, keyLabel: label)
    }

    func testNamesAreDifferent() {
        let titles = ShortcutAction.allCases.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
        XCTAssertFalse(titles.contains(""))
    }

    func testClashes() {
        let command = KeyboardShortcut.carbonCommand, shift = KeyboardShortcut.carbonShift, control = KeyboardShortcut.carbonControl
        let screenshot = ShortcutClash.system(keyCode: 20, modifiers: Int(command | shift))!
        // ⌃→ as macOS lists it, with its fn flag.
        let space = ShortcutClash.system(keyCode: 124, modifiers: 0x21000)!
        let system = [screenshot, space]
        XCTAssertEqual(ShortcutClash.find(for: key(20, command | shift, "3"), others: [], system: system), .macOS)
        XCTAssertEqual(ShortcutClash.find(for: key(124, control, "→"), others: [], system: system), .macOS)
        XCTAssertNil(ShortcutClash.find(for: key(20, command, "3"), others: [("Mute", nil)], system: system))
        XCTAssertEqual(ShortcutClash.find(for: key(20, command | shift, "3"), others: [("Mute", nil), ("Focus", key(20, command | shift))], system: system), .navaja("Focus"))
    }

    func testSkipsSystemShortcutsWithoutAKey() {
        XCTAssertNil(ShortcutClash.system(keyCode: 0xFFFF, modifiers: 0x100))
        XCTAssertNil(ShortcutClash.system(keyCode: -1, modifiers: 0))
    }
}
