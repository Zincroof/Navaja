import XCTest

final class PrivateTranslateTests: XCTestCase {
    func testCanTranslateValidatesLengthAndWhitespace() {
        XCTAssertFalse(PrivateTranslateCore.canTranslate(text: ""))
        XCTAssertFalse(PrivateTranslateCore.canTranslate(text: "   \n\t  "))
        XCTAssertTrue(PrivateTranslateCore.canTranslate(text: "Hello world"))
        let tooLong = String(repeating: "a", count: PrivateTranslateCore.maxCharacters + 1)
        XCTAssertFalse(PrivateTranslateCore.canTranslate(text: tooLong))
    }

    func testResolveLanguagesHandlesAutoAndSamePair() {
        let same = PrivateTranslateCore.resolveLanguages(source: "en", target: "en", sample: "Hello")
        XCTAssertEqual(same.source, "en")
        XCTAssertEqual(same.target, "es")

        let spanishSame = PrivateTranslateCore.resolveLanguages(source: "es", target: "es", sample: "Hola")
        XCTAssertEqual(spanishSame.source, "es")
        XCTAssertEqual(spanishSame.target, "en")

        let auto = PrivateTranslateCore.resolveLanguages(source: "auto", target: "fr", sample: "This is clearly an English sentence.")
        XCTAssertEqual(auto.source, "en")
        XCTAssertEqual(auto.target, "fr")
    }

    func testSwapCodesHandlesAutoSource() {
        let swapped = PrivateTranslateCore.swapCodes(source: "auto", target: "de", detected: "en")
        XCTAssertEqual(swapped.source, "de")
        XCTAssertEqual(swapped.target, "en")

        let fallbackSwap = PrivateTranslateCore.swapCodes(source: "auto", target: "en", detected: nil)
        XCTAssertEqual(fallbackSwap.source, "en")
        XCTAssertEqual(fallbackSwap.target, "es")
    }

    func testHistoryDeduplicatesAndCaps() {
        var history: [PrivateTranslateCore.HistoryItem] = []
        for i in 0..<(PrivateTranslateCore.maxHistoryItems + 5) {
            let item = PrivateTranslateCore.HistoryItem(
                sourceText: "Word \(i)",
                translatedText: "Palabra \(i)",
                sourceCode: "en",
                targetCode: "es"
            )
            history = PrivateTranslateCore.appendHistory(item, to: history)
        }
        XCTAssertEqual(history.count, PrivateTranslateCore.maxHistoryItems)
        XCTAssertEqual(history.first?.sourceText, "Word \(PrivateTranslateCore.maxHistoryItems + 4)")

        let duplicate = PrivateTranslateCore.HistoryItem(
            sourceText: "Word 10",
            translatedText: "Palabra 10 updated",
            sourceCode: "en",
            targetCode: "es"
        )
        history = PrivateTranslateCore.appendHistory(duplicate, to: history)
        XCTAssertEqual(history.first?.translatedText, "Palabra 10 updated")
        XCTAssertEqual(history.filter { $0.sourceText == "Word 10" }.count, 1)
    }
}
