import XCTest

final class FloatingNoteTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 860)

    func testTitle() {
        XCTAssertEqual(FloatingNote(text: "\n  \n  Milk \nBread", frame: .zero).title, "Milk")
        XCTAssertEqual(FloatingNote(text: String(repeating: "a", count: 200), frame: .zero).title.count, 81)
        XCTAssertTrue(FloatingNote(text: " \n\t", frame: .zero).isEmpty)
    }

    func testReadingNewerFiles() throws {
        let id = UUID()
        let note = try JSONDecoder().decode(FloatingNote.self, from: Data(#"{"id":"\#(id.uuidString)","text":"Hi","tint":"plaid","size":99,"extra":1}"#.utf8))
        XCTAssertEqual(note.id, id)
        XCTAssertEqual(note.text, "Hi")
        XCTAssertEqual(note.tint, .yellow)
        XCTAssertEqual(note.size, .medium)
        XCTAssertTrue(note.isOpen)
        let own = FloatingNote(text: "A", tint: .blue, frame: CGRect(x: 1, y: 2, width: 3, height: 4))
        XCTAssertEqual(try JSONDecoder().decode(FloatingNote.self, from: JSONEncoder().encode(own)), own)
    }

    func testFitting() {
        let inside = CGRect(x: 100, y: 100, width: 260, height: 220)
        XCTAssertEqual(FloatingNote.fit(inside, into: [screen]), inside)
        let half = CGRect(x: 1300, y: 100, width: 260, height: 220)
        XCTAssertEqual(FloatingNote.fit(half, into: [screen]), half)
        XCTAssertEqual(FloatingNote.fit(CGRect(x: 3000, y: -500, width: 260, height: 220), into: [screen]), CGRect(x: 1180, y: 0, width: 260, height: 220))
        XCTAssertEqual(FloatingNote.fit(CGRect(x: 5000, y: 0, width: 3000, height: 3000), into: [screen]), screen)
        XCTAssertEqual(FloatingNote.fit(inside, into: []), inside)
    }

    func testPlacing() {
        let first = FloatingNote.place(on: screen, others: []), second = FloatingNote.place(on: screen, others: [first])
        XCTAssertEqual(first, CGRect(x: 1156, y: 616, width: 260, height: 220))
        XCTAssertEqual(second.origin, CGPoint(x: 1128, y: 588))
        let tiny = CGRect(x: 0, y: 0, width: 270, height: 230)
        XCTAssertEqual(FloatingNote.place(on: tiny, others: []).midX, 135)
    }
}
