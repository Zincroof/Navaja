import XCTest

final class LogitechHIDPPTests: XCTestCase {
    // As a mouse answered.
    private let range = MouseDPIRange(list: [0x00, 0xC8, 0xE0, 0x32, 0x2E, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0, 0])

    func testReadsTheRange() {
        XCTAssertEqual(range?.lowest, 200)
        XCTAssertEqual(range?.highest, 12000)
        XCTAssertEqual(range?.step, 50)
        XCTAssertNil(MouseDPIRange(list: [0, 0]))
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

    func testNewerMiceListSeveralSteps() throws {
        // 100 to 200 by 1, to 500 by 2, to 1000 by 5; the closing zero comes in the second message.
        let first: [UInt8] = [0x00, 0x64, 0xE0, 0x01, 0x00, 0xC8, 0xE0, 0x02, 0x01, 0xF4, 0xE0, 0x05, 0x03]
        XCTAssertFalse(MouseDPIRange.isComplete([]))
        XCTAssertFalse(MouseDPIRange.isComplete(first))
        let all = first + [0xE8, 0x00, 0x00]
        XCTAssertTrue(MouseDPIRange.isComplete(all))
        let range = try XCTUnwrap(MouseDPIRange(list: all))
        XCTAssertEqual([range.lowest, range.highest, range.step], [100, 1000, 5])
    }

    func testDPICommands() {
        let old = MouseDPIControl(feature: 7), new = MouseDPIControl(feature: 9, isExtended: true, liftOff: 2)
        XCTAssertEqual(old.setFunction, 3)
        XCTAssertEqual(old.arguments(1600), [0, 0x06, 0x40])
        XCTAssertEqual(new.setFunction, 6)
        XCTAssertEqual(new.arguments(1600), [0, 0x06, 0x40, 0x06, 0x40, 2])
    }
}
