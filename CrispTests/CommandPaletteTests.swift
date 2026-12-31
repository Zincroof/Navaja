import XCTest

final class CommandPaletteTests: XCTestCase {
    func testInlineCalculationRanksFirst() {
        let results = CommandPaletteEngine.search(query: "12 * 12", snippets: [])
        XCTAssertEqual(results.first?.kind, .calculation(formatted: "144", detail: "Press Return to copy result"))
    }

    func testMatchesBuiltInToolsByKeyword() {
        let results = CommandPaletteEngine.search(query: "ghostty", snippets: [])
        XCTAssertTrue(results.contains(where: { $0.kind == .tool(id: "terminal-themes") }))
    }

    func testMatchesUserSnippetsByTrigger() {
        let snippet = CommandPaletteEngine.Snippet(trigger: ";addr", title: "Office Address", body: "123 Main St")
        let results = CommandPaletteEngine.search(query: ";addr", snippets: [snippet])
        XCTAssertTrue(results.contains(where: {
            if case .snippet(let match) = $0.kind { return match.id == snippet.id }
            return false
        }))
    }

    func testFindsEveryTool() {
        for tool in FeatureCatalog.features where tool.shipped && tool.id != "command-palette" {
            let ids = CommandPaletteEngine.search(query: tool.name, snippets: []).map(\.kind)
            let other = ["disk-cleaner": "mole-tools"][tool.id]
            XCTAssertTrue(ids.contains(.tool(id: tool.id)) || other.map { ids.contains(.tool(id: $0)) } == true, tool.name)
        }
        XCTAssertTrue(CommandPaletteEngine.search(query: "dim", snippets: []).contains { $0.kind == .tool(id: "extra-dim") })
    }

    func testEmojiSearch() {
        let results = CommandPaletteEngine.search(query: "rocket", snippets: [])
        XCTAssertTrue(results.contains(where: {
            if case .emoji(let entry) = $0.kind { return entry.symbol == "🚀" }
            return false
        }))
    }

    func testValidWebURLOnlyAllowsHttpAndHttps() {
        XCTAssertNotNil(CommandPaletteEngine.validWebURL(from: "https://navaja.ca"))
        XCTAssertNil(CommandPaletteEngine.validWebURL(from: "javascript:alert(1)"))
        XCTAssertNil(CommandPaletteEngine.validWebURL(from: "file:///etc/passwd"))
        XCTAssertNil(CommandPaletteEngine.validWebURL(from: "not a url"))
    }

    func testEmptyQueryListsToolsAndSnippetsWithoutEmojiFlood() {
        let snippet = CommandPaletteEngine.Snippet(trigger: ";sig", title: "Signature", body: "Best,")
        let results = CommandPaletteEngine.search(query: "", snippets: [snippet])
        XCTAssertTrue(results.contains(where: { $0.kind == .tool(id: "auto-calculator") }))
        XCTAssertTrue(results.contains(where: {
            if case .snippet = $0.kind { return true }
            return false
        }))
        XCTAssertFalse(results.contains(where: {
            if case .emoji = $0.kind { return true }
            return false
        }))
    }
}
