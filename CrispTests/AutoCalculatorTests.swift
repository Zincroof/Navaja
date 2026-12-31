import XCTest

final class AutoCalculatorTests: XCTestCase {
    func testBasicArithmeticAndPrecedence() {
        let result = AutoCalculatorService.evaluate("2 + 3 * 4")
        XCTAssertEqual(result?.kind, .expression)
        XCTAssertEqual(result?.formatted, "14")
    }

    func testParenthesesAndUnicodeOperators() {
        let result = AutoCalculatorService.evaluate("(10 + 5) × 2 ÷ 3 − 1")
        XCTAssertEqual(result?.formatted, "9")
    }

    func testCurrencyAndCommas() {
        let result = AutoCalculatorService.evaluate("$1,250.50 * 1.13 =")
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.value ?? 0, 1413.065, accuracy: 0.0001)
    }

    func testPercentAndPower() {
        XCTAssertEqual(AutoCalculatorService.evaluate("200 * 15%")?.formatted, "30")
        XCTAssertEqual(AutoCalculatorService.evaluate("2 ^ 10")?.formatted, "1,024")
    }

    func testPercentOfWhatCameBefore() {
        for (text, answer) in [("80 + 15%", 92.0), ("80 - 25%", 60), ("15% of 80", 12), ("15% of 80 + 3", 15), ("50% + 10%", 0.55), ("80 + 2 * 50%", 81), ("(10%) + 1", 1.1), ("200 * 10%", 20)] {
            XCTAssertEqual(AutoCalculatorService.evaluate(text)?.value ?? .nan, answer, accuracy: 1e-9, text)
        }
    }

    func testMultiLineListSum() {
        let list = """
        $12.50
        1,000.00
        -50
        """
        let result = AutoCalculatorService.evaluate(list)
        XCTAssertEqual(result?.kind, .listSum(count: 3))
        XCTAssertEqual(result?.formatted, "962.5")
    }

    func testRejectsInvalidAndDivisionByZero() {
        XCTAssertNil(AutoCalculatorService.evaluate(""))
        XCTAssertNil(AutoCalculatorService.evaluate("10 / 0"))
        XCTAssertNil(AutoCalculatorService.evaluate("hello world"))
        XCTAssertNil(AutoCalculatorService.evaluate("(2 + 3"))
        XCTAssertNil(AutoCalculatorService.evaluate("12\nnot a number"))
    }
}
