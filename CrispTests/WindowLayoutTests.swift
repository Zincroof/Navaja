import XCTest

final class WindowLayoutTests: XCTestCase {
    private let area = CGRect(x: 0, y: 30, width: 1200, height: 900)

    func testHalvesFillTheAreaWithoutAGap() {
        let left = WindowPlacement.leftHalf.frame(for: .zero, in: area, gap: 0)
        let right = WindowPlacement.rightHalf.frame(for: .zero, in: area, gap: 0)
        XCTAssertEqual(left, CGRect(x: 0, y: 30, width: 600, height: 900))
        XCTAssertEqual(right.minX, left.maxX)
        XCTAssertEqual(right.maxX, area.maxX)
    }

    func testGapIsTheSameAtEdgesAndBetween() {
        let left = WindowPlacement.leftHalf.frame(for: .zero, in: area, gap: 10)
        let right = WindowPlacement.rightHalf.frame(for: .zero, in: area, gap: 10)
        XCTAssertEqual(left.minX - area.minX, 10)
        XCTAssertEqual(right.minX - left.maxX, 10)
        XCTAssertEqual(area.maxX - right.maxX, 10)
        XCTAssertEqual(left.minY - area.minY, 10)
    }

    func testEveryLayoutCoversTheAreaOnce() {
        for layout in ZoneLayout.allCases {
            XCTAssertEqual(layout.zones.reduce(0) { $0 + $1.width * $1.height }, 1, accuracy: 0.0001)
            for (index, zone) in layout.zones.enumerated() {
                XCTAssertEqual(layout.index(at: CGPoint(x: zone.midX, y: zone.midY)), index)
            }
        }
    }

    func testMovedKeepsItsShareAndStaysInside() {
        let other = CGRect(x: 1200, y: 0, width: 2400, height: 1800)
        XCTAssertEqual(WindowLayout.moved(CGRect(x: 600, y: 30, width: 600, height: 900), from: area, to: other),
                       CGRect(x: 2400, y: 0, width: 1200, height: 1800))
        let outside = WindowLayout.moved(CGRect(x: 1000, y: 800, width: 600, height: 600), from: area, to: other)
        XCTAssertTrue(other.contains(outside))
    }

    func testCenterKeepsTheSizeAndFlipIsItsOwnInverse() {
        let frame = WindowPlacement.center.frame(for: CGRect(x: 5, y: 5, width: 400, height: 300), in: area, gap: 10)
        XCTAssertEqual(frame, CGRect(x: 400, y: 330, width: 400, height: 300))
        XCTAssertEqual(WindowLayout.flipped(WindowLayout.flipped(frame, primaryHeight: 1000), primaryHeight: 1000), frame)
    }
}
