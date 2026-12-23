import XCTest

final class WorkspaceTests: XCTestCase {
    private let mac = Workspace.Display(id: "mac", frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
    private let desk = Workspace.Display(id: "desk", frame: CGRect(x: 1000, y: -200, width: 2000, height: 1000))

    func testThereAndBack() throws {
        let frame = CGRect(x: 1200, y: -100, width: 1000, height: 700)
        let saved = try XCTUnwrap(Workspace.save(frame, on: [mac, desk]))
        XCTAssertEqual(saved.display, "desk")
        XCTAssertEqual(Workspace.frame(of: saved, on: [mac, desk]), frame)
        // The display moved, and now has half the size.
        let small = Workspace.Display(id: "desk", frame: CGRect(x: -1000, y: 0, width: 1000, height: 500))
        XCTAssertEqual(Workspace.frame(of: saved, on: [mac, small]), CGRect(x: -900, y: 50, width: 500, height: 350))
    }

    func testMostlyOnOneDisplay() {
        XCTAssertEqual(Workspace.save(CGRect(x: 700, y: 0, width: 400, height: 300), on: [mac, desk])?.display, "mac")
        XCTAssertNil(Workspace.save(CGRect(x: 9000, y: 0, width: 400, height: 300), on: [mac, desk]))
    }

    func testWithoutItsDisplay() throws {
        let saved = try XCTUnwrap(Workspace.save(CGRect(x: 2600, y: 500, width: 600, height: 400), on: [mac, desk]))
        let frame = try XCTUnwrap(Workspace.frame(of: saved, on: [mac]))
        XCTAssertTrue(mac.frame.contains(frame))
        XCTAssertNil(Workspace.frame(of: saved, on: []))
    }

    func testNearestWindows() {
        func rect(_ x: Double) -> CGRect { CGRect(x: x, y: 0, width: 100, height: 100) }
        XCTAssertEqual(Workspace.match([rect(500), rect(0)], to: [rect(0), rect(510)]), [1, 0])
        XCTAssertEqual(Workspace.match([rect(300), rect(0), rect(20)], to: [rect(10), rect(320)]).compactMap { $0 }.count, 2)
        XCTAssertEqual(Workspace.match([rect(5)], to: [rect(900), rect(0)]), [1])
        XCTAssertEqual(Workspace.match([], to: [rect(0)]), [])
        XCTAssertEqual(Workspace.match([rect(0)], to: []), [nil])
    }

    func testNamesAndSaving() throws {
        XCTAssertEqual(Workspace.newName("Workspace", besides: ["Workspace 1", "Work", "Workspace 3"]), "Workspace 2")
        let one = Workspace(name: "Work", apps: [.init(bundleID: "com.a", name: "A", windows: [.init(display: "mac", x: 0, y: 0, width: 1, height: 1)])], hidesOthers: true)
        XCTAssertEqual(try JSONDecoder().decode([Workspace].self, from: JSONEncoder().encode([one])), [one])
    }
}
