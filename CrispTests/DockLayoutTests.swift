import XCTest

final class DockLayoutTests: XCTestCase {
    private let display = CGRect(x: 0, y: 0, width: 1500, height: 1000)
    private let icon = CGRect(x: 700, y: 940, width: 50, height: 60)

    func testClicks() {
        XCTAssertEqual(DockLayout.click(isInFront: true, open: 2, putAway: 0), .putAway)
        XCTAssertEqual(DockLayout.click(isInFront: false, open: 2, putAway: 0), .nothing)
        XCTAssertEqual(DockLayout.click(isInFront: true, open: 0, putAway: 2), .bringBack)
        XCTAssertEqual(DockLayout.click(isInFront: false, open: 0, putAway: 2), .bringBack)
        XCTAssertEqual(DockLayout.click(isInFront: true, open: 0, putAway: 0), .nothing)
        XCTAssertEqual(DockLayout.click(isInFront: false, open: 1, putAway: 1), .nothing)
    }

    func testPanelPlace() {
        let size = CGSize(width: 300, height: 200)
        XCTAssertEqual(DockLayout.panel(size, icon: icon, display: display), CGRect(x: 575, y: 734, width: 300, height: 200))
        XCTAssertEqual(DockLayout.panel(size, icon: CGRect(x: 0, y: 10, width: 60, height: 50), display: display), CGRect(x: 66, y: 8, width: 300, height: 200))
        XCTAssertEqual(DockLayout.panel(size, icon: CGRect(x: 1440, y: 500, width: 60, height: 50), display: display), CGRect(x: 1134, y: 425, width: 300, height: 200))
        XCTAssertEqual(DockLayout.panel(size, icon: CGRect(x: 5, y: 940, width: 50, height: 60), display: display).minX, 8)
    }

    func testStaysOpenOnTheWay() {
        let panel = DockLayout.panel(CGSize(width: 300, height: 200), icon: icon, display: display)
        XCTAssertTrue(DockLayout.isKept(CGPoint(x: 720, y: 960), icon: icon, panel: panel))
        XCTAssertTrue(DockLayout.isKept(CGPoint(x: 720, y: 937), icon: icon, panel: panel))
        XCTAssertTrue(DockLayout.isKept(CGPoint(x: 600, y: 800), icon: icon, panel: panel))
        XCTAssertFalse(DockLayout.isKept(CGPoint(x: 600, y: 970), icon: icon, panel: panel))
        XCTAssertFalse(DockLayout.isKept(CGPoint(x: 720, y: 500), icon: icon, panel: panel))
    }

    func testSizes() {
        XCTAssertEqual(DockLayout.size(3, pictures: false, display: display).height, 3 * DockLayout.row.height + 20)
        XCTAssertEqual(DockLayout.columns(3, pictures: true, display: display), 3)
        XCTAssertEqual(DockLayout.columns(12, pictures: true, display: display), 5)
        XCTAssertEqual(DockLayout.size(12, pictures: true, display: display), CGSize(width: 5 * 204 + 20, height: 3 * 160 + 20))
        XCTAssertLessThanOrEqual(DockLayout.size(60, pictures: false, display: display).height, 700)
        XCTAssertTrue(DockLayout.isNear(CGPoint(x: 700, y: 950), display: display))
        XCTAssertFalse(DockLayout.isNear(CGPoint(x: 700, y: 500), display: display))
    }
}
