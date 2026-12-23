import XCTest

final class JumpMapTests: XCTestCase {
    private let main = CGRect(x: 0, y: 0, width: 1000, height: 500), left = CGRect(x: -2000, y: -500, width: 2000, height: 1000)

    private func map() throws -> JumpMap {
        try XCTUnwrap(JumpMap(displays: [main, left], fitting: CGSize(width: 328, height: 1000)))
    }

    func testFits() throws {
        let map = try map()
        XCTAssertEqual(map.scale, 0.1, accuracy: 0.0001)
        XCTAssertEqual(map.size.width, 328, accuracy: 0.001)
        XCTAssertEqual(map.size.height, 128, accuracy: 0.001)
        XCTAssertEqual(map.displays, [left, main])
        XCTAssertEqual(map.place(of: main), CGRect(x: 214, y: 64, width: 100, height: 50))
        XCTAssertNil(JumpMap(displays: [], fitting: map.size))
    }

    func testThereAndBack() throws {
        let map = try map()
        for point in [CGPoint(x: 10, y: 10), CGPoint(x: -1999, y: -499), CGPoint(x: 900, y: 400)] {
            let back = map.target(of: map.place(of: point))
            XCTAssertEqual(back.x, point.x, accuracy: 0.001)
            XCTAssertEqual(back.y, point.y, accuracy: 0.001)
        }
    }

    func testStaysOnADisplay() throws {
        let map = try map()
        // Above the main display there is nothing.
        XCTAssertEqual(map.target(of: map.place(of: CGPoint(x: 800, y: -100))), CGPoint(x: 800, y: 0))
        XCTAssertEqual(map.target(of: CGPoint(x: 9999, y: 9999)), CGPoint(x: 999, y: 499))
        XCTAssertEqual(map.center(ofDisplay: 1), CGPoint(x: -1000, y: 0))
        XCTAssertNil(map.center(ofDisplay: 0))
        XCTAssertNil(map.center(ofDisplay: 3))
    }
}
