import XCTest

final class SnippetExpanderTests: XCTestCase {
    private func run(_ text: String, _ codes: [String]) -> [SnippetExpander.Match] {
        var expander = SnippetExpander()
        return text.compactMap { expander.type(String($0), codes: codes) }
    }

    func testSignCodesCountAtOnce() {
        XCTAssertEqual(run("Hi ;addr", [";sig", ";addr"]), [.init(index: 1, delete: 5, suffix: "")])
        XCTAssertEqual(run("x;addr", [";addr"]).count, 1)
        XCTAssertEqual(run(";add", [";addr"]), [])
        XCTAssertEqual(run(";ADDR", [";addr"]), [])
        XCTAssertEqual(run(";addr;addr", [";addr"]).count, 2)
    }

    func testWordsWaitForTheEnd() {
        XCTAssertEqual(run("omw", ["omw"]), [])
        XCTAssertEqual(run("omw ", ["omw"]), [.init(index: 0, delete: 4, suffix: " ")])
        XCTAssertEqual(run("ok omw.", ["omw"]), [.init(index: 0, delete: 4, suffix: ".")])
        XCTAssertEqual(run("omwards ", ["omw"]), [])
        XCTAssertEqual(run("tomw ", ["omw"]), [])
    }

    func testDeletingAndReset() {
        var expander = SnippetExpander()
        for letter in ";adx" { XCTAssertNil(expander.type(String(letter), codes: [";addr"])) }
        expander.deleteBackward()
        XCTAssertNil(expander.type("d", codes: [";addr"]))
        XCTAssertNotNil(expander.type("r", codes: [";addr"]))
        XCTAssertEqual(expander.typed, "")
        for letter in ";add" { _ = expander.type(String(letter), codes: [";addr"]) }
        expander.reset()
        XCTAssertNil(expander.type("r", codes: [";addr"]))
        expander.reset()
        expander.deleteBackward()
        for _ in 0..<500 { _ = expander.type("a", codes: []) }
        XCTAssertLessThanOrEqual(expander.typed.count, 48)
    }

    func testEmptyAndLongestCodes() {
        XCTAssertEqual(run("abc ", ["", ""]), [])
        XCTAssertEqual(run("a;b", ["b", ";b", "a;b"]).map(\.index), [1])
    }

    func testProblems() {
        XCTAssertEqual(SnippetExpander.problem(with: 1, codes: [";a", ";addr"]), .hidden(by: ";a"))
        XCTAssertNil(SnippetExpander.problem(with: 0, codes: [";a", ";addr"]))
        XCTAssertEqual(SnippetExpander.problem(with: 0, codes: [";a", ";a"]), .same(";a"))
        XCTAssertNil(SnippetExpander.problem(with: 0, codes: ["", ""]))
        XCTAssertNil(SnippetExpander.problem(with: 1, codes: ["om", "omw"]))
    }

    func testFill() {
        let one = SnippetExpander.fill("On {date} at {time}: {clipboard} {x} {", date: "May 1", time: "9:41", clipboard: "{date}")
        XCTAssertEqual(one.text, "On May 1 at 9:41: {date} {x} {")
        XCTAssertEqual(one.back, 0)
        let two = SnippetExpander.fill("Hi {cursor},\nBest", date: "", time: "", clipboard: "")
        XCTAssertEqual(two.text, "Hi ,\nBest")
        XCTAssertEqual(two.back, 6)
    }
}
