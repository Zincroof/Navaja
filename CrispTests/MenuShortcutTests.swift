import XCTest

final class MenuShortcutTests: XCTestCase {
    private func text(_ character: String?, _ keyCode: Int? = nil, _ modifiers: Int = 0) -> String? {
        MenuShortcut.text(character: character, keyCode: keyCode, modifiers: modifiers)
    }

    /// As Finder and Firefox describe theirs.
    func testRealMenus() {
        XCTAssertEqual(text("s"), "⌘S")
        XCTAssertEqual(text("\u{8}", 51, 1), "⇧⌘⌫")
        XCTAssertEqual(text("\u{238b}", 53, 2), "⌥⌘⎋")
        XCTAssertEqual(text("\u{F700}", 126, 4), "⌃⌘↑")
        XCTAssertEqual(text(nil, 123, 28), "🌐⌃←")
        XCTAssertEqual(text("F", nil, 24), "🌐F")
        XCTAssertEqual(text("\t", 48, 13), "⌃⇧⇥")
        XCTAssertEqual(text("🌐", 128, 8), "🌐")
        XCTAssertEqual(text("\u{F728}", 117, 8), "⌦")
    }

    func testNoShortcut() {
        XCTAssertNil(text(nil))
        XCTAssertNil(text(""))
        XCTAssertNil(text("\u{F728}"))
        XCTAssertNil(text("\u{8}"))
    }

    func testOnlyClicksTeach() {
        XCTAssertTrue(MenuShortcut.isClicked(sinceClick: 0.1, sinceKey: 4))
        XCTAssertFalse(MenuShortcut.isClicked(sinceClick: 0.5, sinceKey: 0.05))
        XCTAssertFalse(MenuShortcut.isClicked(sinceClick: 5, sinceKey: 9))
    }
}
