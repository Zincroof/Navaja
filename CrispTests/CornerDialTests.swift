import XCTest

final class CornerDialTests: XCTestCase {
    func testCorners() {
        // A second display, left of and above the main one.
        let screen = CGRect(x: -1000, y: -500, width: 1000, height: 500)
        func corner(_ x: Double, _ y: Double) -> CornerDial.Corner? { CornerDial.corner(at: CGPoint(x: x, y: y), of: screen) }
        XCTAssertEqual(corner(-1000, -500), .topLeft)
        XCTAssertEqual(corner(-1, -499), .topRight)
        XCTAssertEqual(corner(-980, -10), .bottomLeft)
        XCTAssertEqual(corner(-0.5, -0.5), .bottomRight)
        XCTAssertNil(corner(-500, -499))
        XCTAssertNil(corner(-1000, -250))
        XCTAssertNil(corner(5, 5))
    }

    func testNotches() {
        var dial = CornerDial()
        XCTAssertEqual(dial.turn(.init(distance: 0.1, isNotch: true), inCorner: true).steps, 1)
        XCTAssertEqual(dial.turn(.init(distance: -9, isNotch: true), inCorner: true).steps, -1)
        XCTAssertFalse(dial.turn(.init(distance: 1, isNotch: true), inCorner: false).takes)
        // Sideways only: nothing turns, and nothing scrolls either.
        let sideways = dial.turn(.init(distance: 0, isNotch: true), inCorner: true)
        XCTAssertTrue(sideways.takes)
        XCTAssertEqual(sideways.steps, 0)
    }

    func testFingers() {
        var dial = CornerDial()
        func turn(_ distance: Double, begins: Bool = false, coasts: Bool = false, inCorner: Bool = true) -> (takes: Bool, steps: Int) {
            dial.turn(.init(distance: distance, begins: begins, coasts: coasts), inCorner: inCorner)
        }
        XCTAssertEqual(turn(0, begins: true).steps, 0)
        XCTAssertEqual(turn(20).steps, 0)
        XCTAssertEqual(turn(10).steps, 1)
        XCTAssertEqual(turn(-20).steps, 0)
        XCTAssertEqual(turn(-4).steps, -1)
        XCTAssertEqual(turn(5000).steps, 3)
        // Coasting is kept from the app but turns nothing.
        XCTAssertTrue(turn(100, coasts: true).takes)
        XCTAssertEqual(turn(100, coasts: true).steps, 0)
        // Began elsewhere: stays with the app, even if the pointer ends up in the corner.
        XCTAssertFalse(turn(30, begins: true, inCorner: false).takes)
        XCTAssertFalse(turn(30).takes)
        XCTAssertFalse(turn(30, coasts: true).takes)
    }
}
