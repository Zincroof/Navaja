import XCTest

final class LogitechHIDPPTests: XCTestCase {
    // As a G305 answered.
    private let range = MouseDPIRange(answer: [0x00, 0x00, 0xC8, 0xE0, 0x32, 0x2E, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0, 0])

    func testReadsTheRange() {
        XCTAssertEqual(range?.lowest, 200)
        XCTAssertEqual(range?.highest, 12000)
        XCTAssertEqual(range?.step, 50)
        XCTAssertNil(MouseDPIRange(answer: [0, 0, 0]))
    }

    func testValuesStayOnTheSteps() throws {
        let range = try XCTUnwrap(self.range)
        XCTAssertEqual(range.nearest(3210), 3200)
        XCTAssertEqual(range.nearest(50), 200)
        XCTAssertEqual(range.nearest(99999), 12000)
        for dpi in [200, 800, 1600, 3200, 12000] { XCTAssertEqual(range.dpi(at: range.position(dpi)), dpi) }
    }

    func testAnswersAreMatched() {
        let request = LogitechHIDPP.request(device: 1, index: 0x1A, function: 2, [0])
        XCTAssertEqual(request.count, 20)
        XCTAssertEqual(LogitechHIDPP.reply([0x11, 1, 0x1A, 0x2A, 0, 0x0C, 0x80], to: request), .answer([0, 0x0C, 0x80]))
        XCTAssertEqual(LogitechHIDPP.reply([0x11, 1, 0xFF, 0x1A, 0x2A, 2], to: request), .failed)
        XCTAssertEqual(LogitechHIDPP.reply([0x11, 1, 0x1A, 0x00, 0, 0, 0], to: request), .unrelated)
        XCTAssertEqual(LogitechHIDPP.reply([0x11, 2, 0x1A, 0x2A, 0, 0, 0], to: request), .unrelated)
    }
}
