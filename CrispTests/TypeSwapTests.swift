import XCTest

final class TypeSwapTests: XCTestCase {
    private func makeSlot(
        pid: Int32,
        app: String,
        windowTitle: String = "",
        windowID: UInt32? = nil,
        bundleID: String = "com.example.app",
        role: String = "AXTextArea",
        isTerminal: Bool = false
    ) -> TypeSwapCore.InputSlot {
        let id = TypeSwapCore.InputSlot.makeID(pid: pid, windowID: windowID, windowTitle: windowTitle)
        return TypeSwapCore.InputSlot(
            id: id,
            pid: pid,
            bundleID: bundleID,
            appName: app,
            windowTitle: windowTitle,
            windowID: windowID,
            role: role,
            isTerminal: isTerminal,
            lastFocusedAt: Date()
        )
    }

    func testTextInputRoleDetectionAndPasswordExclusion() {
        XCTAssertTrue(TypeSwapCore.isTextInputRole("AXTextField"))
        XCTAssertTrue(TypeSwapCore.isTextInputRole("AXTextArea"))
        XCTAssertTrue(TypeSwapCore.isTextInputRole("AXComboBox"))
        XCTAssertTrue(TypeSwapCore.isTextInputRole("AXSearchField"))
        XCTAssertTrue(TypeSwapCore.isTextInputRole("AXWebArea", editable: true))
        XCTAssertFalse(TypeSwapCore.isTextInputRole("AXWebArea", editable: false))
        XCTAssertFalse(TypeSwapCore.isTextInputRole("AXButton"))
        // Password fields must always be excluded.
        XCTAssertFalse(TypeSwapCore.isTextInputRole("AXTextField", subrole: "AXSecureTextField", editable: true))
    }

    func testMRURecordReorderCapAndPrune() {
        var tracker = TypeSwapCore.MRUTracker()
        let notes = makeSlot(pid: 100, app: "Notes", windowID: 1)
        let chrome = makeSlot(pid: 200, app: "Chrome", windowTitle: "Chat", windowID: 2)
        let whatsapp = makeSlot(pid: 300, app: "WhatsApp", windowID: 3)

        tracker.record(notes, maxSlots: 2)
        tracker.record(chrome, maxSlots: 2)
        XCTAssertEqual(tracker.slots.map(\.appName), ["Chrome", "Notes"])

        // Re-focusing Notes moves it to front without duplicating.
        tracker.record(notes, maxSlots: 2)
        XCTAssertEqual(tracker.slots.map(\.appName), ["Notes", "Chrome"])

        // Adding a third caps at maxSlots (2).
        tracker.record(whatsapp, maxSlots: 2)
        XCTAssertEqual(tracker.slots.map(\.appName), ["WhatsApp", "Notes"])

        // Pruning drops terminated PIDs.
        tracker.prune(runningPIDs: [100])
        XCTAssertEqual(tracker.slots.map(\.appName), ["Notes"])
    }

    func testTerminalFilteringAndDetection() {
        XCTAssertTrue(TypeSwapCore.isTerminalBundleID("com.apple.Terminal"))
        XCTAssertTrue(TypeSwapCore.isTerminalBundleID("com.mitchellh.ghostty"))
        XCTAssertFalse(TypeSwapCore.isTerminalBundleID("com.apple.Safari"))

        var tracker = TypeSwapCore.MRUTracker()
        tracker.record(makeSlot(pid: 1, app: "Notes", windowID: 1), maxSlots: 8)
        tracker.record(makeSlot(pid: 2, app: "Ghostty", windowID: 2, bundleID: "com.mitchellh.ghostty", isTerminal: true), maxSlots: 8)

        XCTAssertEqual(tracker.available(includeTerminals: true).count, 2)
        XCTAssertEqual(tracker.available(includeTerminals: false).map(\.appName), ["Notes"])
    }

    func testCycleIndexWrapAround() {
        XCTAssertNil(TypeSwapCore.nextCycleIndex(currentIndex: nil, count: 0))
        XCTAssertEqual(TypeSwapCore.nextCycleIndex(currentIndex: nil, count: 1), 0)
        // First press with >=2 items jumps straight to previous item (index 1).
        XCTAssertEqual(TypeSwapCore.nextCycleIndex(currentIndex: nil, count: 3), 1)
        XCTAssertEqual(TypeSwapCore.nextCycleIndex(currentIndex: 1, count: 3), 2)
        XCTAssertEqual(TypeSwapCore.nextCycleIndex(currentIndex: 2, count: 3), 0)
        XCTAssertEqual(TypeSwapCore.nextCycleIndex(currentIndex: 0, count: 3, reverse: true), 2)
    }

    func testDisplayLabelAndStatusSummary() {
        let sameTitle = makeSlot(pid: 1, app: "Notes", windowTitle: "Notes")
        XCTAssertEqual(TypeSwapCore.displayLabel(for: sameTitle), "Notes")

        let longTitle = makeSlot(pid: 2, app: "Chrome", windowTitle: "A very long browser window title that keeps going on and on forever")
        let label = TypeSwapCore.displayLabel(for: longTitle)
        XCTAssertTrue(label.hasPrefix("Chrome — "))
        XCTAssertTrue(label.hasSuffix("…"))

        XCTAssertTrue(TypeSwapCore.statusSummary(isEnabled: false, slotCount: 3, shortcutTitle: "⌥`").contains("Jump between"))
        XCTAssertTrue(TypeSwapCore.statusSummary(isEnabled: true, slotCount: 0, shortcutTitle: "⌥`").contains("Click in a text box"))
        XCTAssertTrue(TypeSwapCore.statusSummary(isEnabled: true, slotCount: 2, shortcutTitle: "⌥`").contains("2 text boxes"))

        var config = TypeSwapCore.Config()
        XCTAssertEqual(config.activeKeyCode, 50)
        XCTAssertEqual(config.activeShortcutTitle, "⌥`")
        config.customKeyCode = 48
        config.customCarbonModifiers = 0x0800 | 0x0200
        config.customKeyLabel = "⇥"
        config.customKeyDisplay = "⌥⇧⇥"
        XCTAssertEqual(config.activeKeyCode, 48)
        XCTAssertEqual(config.activeShortcutTitle, "⌥⇧⇥")
    }
}
