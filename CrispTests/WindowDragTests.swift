import XCTest

final class WindowDragTests: XCTestCase {
    private let mac = CGRect(x: 0, y: 0, width: 1500, height: 1000)
    private let desk = CGRect(x: 1500, y: -200, width: 2000, height: 1000)

    private func zone(_ x: Double, _ y: Double, others: [CGRect] = []) -> CGRect? { EdgeSnap.zone(at: CGPoint(x: x, y: y), on: mac, others: others) }

    func testEdges() {
        XCTAssertNil(zone(700, 500))
        XCTAssertEqual(zone(0, 500), CGRect(x: 0, y: 0, width: 0.5, height: 1))
        XCTAssertEqual(zone(1499, 500), CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        XCTAssertEqual(zone(0, 20), CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        XCTAssertEqual(zone(1499, 990), CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
        XCTAssertEqual(zone(700, 0), CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(zone(100, 999)?.minX, 0)
        XCTAssertEqual(zone(750, 999)?.minX ?? 0, 1.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(zone(1400, 999)?.minX ?? 0, 2.0 / 3, accuracy: 0.0001)
    }

    func testNotBetweenDisplays() {
        XCTAssertNil(zone(1499, 500, others: [desk]))
        // Below the other display the edge is free.
        XCTAssertNotNil(zone(1499, 900, others: [desk]))
        XCTAssertNotNil(zone(0, 500, others: [desk]))
        XCTAssertNil(EdgeSnap.zone(at: CGPoint(x: 1500, y: 300), on: desk, others: [mac]))
    }

    func testMove() {
        let drag = WindowDrag(action: .move, frame: CGRect(x: 100, y: 100, width: 400, height: 300), start: CGPoint(x: 200, y: 200))
        XCTAssertEqual(drag.frame(at: CGPoint(x: 150, y: 260)), CGRect(x: 50, y: 160, width: 400, height: 300))
    }

    func testResizeKeepsTheOppositeCorner() {
        let frame = CGRect(x: 100, y: 100, width: 400, height: 300)
        let end = WindowDrag(action: .resize, frame: frame, start: CGPoint(x: 450, y: 350))
        XCTAssertEqual(end.frame(at: CGPoint(x: 500, y: 330)), CGRect(x: 100, y: 100, width: 450, height: 280))
        let start = WindowDrag(action: .resize, frame: frame, start: CGPoint(x: 120, y: 120))
        XCTAssertEqual(start.frame(at: CGPoint(x: 20, y: 170)), CGRect(x: 0, y: 150, width: 500, height: 250))
        let small = start.frame(at: CGPoint(x: 2000, y: 2000))
        XCTAssertEqual(small.size, WindowDrag.smallest)
        XCTAssertEqual(CGPoint(x: small.maxX, y: small.maxY), CGPoint(x: 500, y: 400))
        XCTAssertEqual(start.origin(for: CGSize(width: 250, height: 200)), CGPoint(x: 250, y: 200))
    }
}
