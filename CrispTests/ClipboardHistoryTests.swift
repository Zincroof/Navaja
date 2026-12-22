import XCTest

final class ClipboardHistoryTests: XCTestCase {
    private typealias Core = ClipboardHistoryCore
    private func picture(_ bytes: Int, _ value: UInt8) -> Core.Content { .picture(Data(repeating: value, count: bytes), width: 1, height: 1) }

    func testCopyingAgainMovesUpAndKeepsThePin() {
        var list = Core()
        list.add(.text("a")); list.add(.text("b"))
        list.togglePin(list.entries[1].id)
        list.add(.text("c")); list.add(.text("a"))
        XCTAssertEqual(list.entries.map(\.content), [.text("a"), .text("c"), .text("b")])
        XCTAssertTrue(list.entries[0].isPinned)
        list.add(.text("d"))
        XCTAssertEqual(list.ordered.first?.content, .text("a"))
    }

    func testOnlyTheOldestUnpinnedGo() {
        var list = Core()
        list.add(.text("pinned"))
        list.togglePin(list.entries[0].id)
        for number in 0..<60 { list.add(.text("\(number)")) }
        XCTAssertEqual(list.entries.count, Core.maxEntries + 1)
        XCTAssertEqual(list.entries.last?.content, .text("pinned"))
        XCTAssertEqual(list.entries.first?.content, .text("59"))
    }

    func testPicturesHaveALimitTogether() {
        var list = Core()
        list.maxPicturesBytes = 100
        list.add(picture(40, 1)); list.add(.text("t")); list.add(picture(40, 2)); list.add(picture(40, 3))
        XCTAssertEqual(list.entries.map(\.content), [picture(40, 3), picture(40, 2), .text("t")])
        for entry in list.entries { list.togglePin(entry.id) }
        list.add(picture(90, 4))
        XCTAssertEqual(list.entries.first?.content, picture(90, 4))
        XCTAssertEqual(list.entries.count, 4)
    }

    func testClearingAndAge() {
        let now = Date()
        var list = Core()
        list.add(.text("pinned"), at: now.addingTimeInterval(-9000))
        list.togglePin(list.entries[0].id)
        list.add(.text("old"), at: now.addingTimeInterval(-3600)); list.add(.text("new"), at: now)
        XCTAssertFalse(list.removeOld(minutes: 0, now: now))
        XCTAssertTrue(list.removeOld(minutes: 60, now: now))
        XCTAssertFalse(list.removeOld(minutes: 60, now: now))
        XCTAssertEqual(list.entries.map(\.content), [.text("new"), .text("pinned")])
        list.clear(keepingPinned: true)
        XCTAssertEqual(list.entries.map(\.content), [.text("pinned")])
        list.clear(keepingPinned: false)
        XCTAssertTrue(list.entries.isEmpty)
    }

    func testWhatACopyIs() {
        XCTAssertEqual(Core.kind(hasFiles: true, text: "photo.png", hasPicture: true), .files)
        XCTAssertEqual(Core.kind(hasFiles: false, text: "a cell", hasPicture: true), .text)
        XCTAssertEqual(Core.kind(hasFiles: false, text: "https://example.com/a.png", hasPicture: true), .picture)
        XCTAssertEqual(Core.kind(hasFiles: false, text: "https://example.com/a.png", hasPicture: false), .text)
        XCTAssertEqual(Core.kind(hasFiles: false, text: nil, hasPicture: true), .picture)
        XCTAssertNil(Core.kind(hasFiles: false, text: " \n", hasPicture: false))
    }

    func testSearch() {
        var list = Core()
        list.add(.files([URL(fileURLWithPath: "/x/Invoice 12.pdf")]))
        XCTAssertTrue(list.entries[0].matches("invoice"))
        XCTAssertFalse(list.entries[0].matches("photo"))
    }
}
