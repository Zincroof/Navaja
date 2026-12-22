import CoreGraphics
import XCTest

final class QuickToolsTests: XCTestCase {
    private func line(_ text: String, x: Double, y: Double) -> QuickToolsCore.TextLine {
        .init(text: text, box: CGRect(x: x, y: y, width: 0.2, height: 0.05))
    }

    func testTextIsReadInOrder() {
        let text = QuickToolsCore.readingOrder([line("below", x: 0.1, y: 0.3), line("right", x: 0.6, y: 0.81), line("left", x: 0.1, y: 0.8)])
        XCTAssertEqual(text, "left right\nbelow")
        XCTAssertEqual(QuickToolsCore.readingOrder([]), "")
    }

    func testFrontWindowSkipsPanelsAndOtherApps() {
        func window(_ pid: pid_t, _ layer: Int, _ rect: CGRect) -> QuickToolsCore.Window { .init(pid: pid, layer: layer, alpha: 1, bounds: rect) }
        let windows = [window(2, 0, CGRect(x: 0, y: 0, width: 500, height: 500)), window(1, 25, CGRect(x: 0, y: 0, width: 400, height: 400)),
                       window(1, 0, CGRect(x: 0, y: 0, width: 20, height: 20)), window(1, 0, CGRect(x: 100, y: 100, width: 200, height: 100))]
        XCTAssertEqual(QuickToolsCore.centerOfFrontWindow(pid: 1, in: windows), CGPoint(x: 200, y: 150))
        XCTAssertNil(QuickToolsCore.centerOfFrontWindow(pid: 9, in: windows))
    }

    func testPointerKeepsItsPlaceOnTheNextDisplay() {
        let displays = [CGRect(x: 0, y: 0, width: 1000, height: 500), CGRect(x: -2000, y: 0, width: 2000, height: 1000)]
        XCTAssertEqual(QuickToolsCore.pointOnNextDisplay(from: CGPoint(x: 500, y: 250), displays: displays), CGPoint(x: -1000, y: 500))
        XCTAssertEqual(QuickToolsCore.pointOnNextDisplay(from: CGPoint(x: -1000, y: 500), displays: displays), CGPoint(x: 500, y: 250))
        XCTAssertNil(QuickToolsCore.pointOnNextDisplay(from: .zero, displays: [displays[0]]))
    }

    func testLsofOutput() {
        let users = QuickToolsCore.fileUsers(lsof: "p10\ncPreview\nf4\nn/Volumes/A/a b.pdf\nf5\nn/Volumes/A/a b.pdf\np11\ncmds\nf3\n")
        XCTAssertEqual(users, [.init(pid: 10, command: "Preview", paths: ["/Volumes/A/a b.pdf"])])
        XCTAssertTrue(QuickToolsCore.fileUsers(lsof: "").isEmpty)
    }

    func testImagesAreNeverEnlargedOrOverwritten() {
        XCTAssertEqual(QuickToolsCore.longestEdge(width: 800, height: 600, limit: 1920), 800)
        XCTAssertEqual(QuickToolsCore.longestEdge(width: 4000, height: 6000, limit: 1920), 1920)
        XCTAssertEqual(QuickToolsCore.longestEdge(width: 800, height: 600, limit: nil), 800)
        XCTAssertEqual(QuickToolsCore.freeName(base: "a", ext: "jpg") { ["a.jpg", "a-2.jpg"].contains($0) }, "a-3.jpg")
    }
}
