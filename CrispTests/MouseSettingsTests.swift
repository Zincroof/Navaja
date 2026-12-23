import XCTest

final class MouseSettingsTests: XCTestCase {
    func testFasterMeansLowerResolutionWithinLimits() {
        XCTAssertEqual(MousePointerSettings().resolution(from: 400), 400)
        XCTAssertEqual(MousePointerSettings(speed: 2).resolution(from: 400), 200)
        XCTAssertEqual(MousePointerSettings(speed: 0.5).resolution(from: 400), 800)
        XCTAssertEqual(MousePointerSettings(speed: 0).resolution(from: 400), 1600)
        XCTAssertEqual(MousePointerSettings(speed: 0.25).resolution(from: 1995), 1995)
        XCTAssertEqual(MousePointerSettings(speed: 4).resolution(from: 12), 10)
    }

    func testButtonVerdicts() {
        func verdict(_ button: Int, _ action: MouseButtonAction, press: Bool = true) -> MouseButtonVerdict {
            .of(button: button, isPress: press, actions: [.middle: action, .back: action])
        }
        XCTAssertEqual(verdict(3, .standard), .pass)
        XCTAssertEqual(verdict(4, .copy), .pass)      // no action chosen
        XCTAssertEqual(verdict(9, .copy), .pass)      // a button the app does not offer
        XCTAssertEqual(verdict(3, .copy), .perform(.copy))
        XCTAssertEqual(verdict(3, .copy, press: false), .swallow)
        XCTAssertEqual(verdict(3, .nothing), .swallow)
        XCTAssertEqual(verdict(3, .middleClick), .middle)
        XCTAssertEqual(verdict(3, .middleClick, press: false), .middle)
        XCTAssertEqual(verdict(2, .middleClick), .pass)
    }

    func testAnAppComesBeforeTheMouse() {
        func first(_ app: String?, _ mouse: String?, _ own: Set<String>) -> String { MouseHome.first(app: app, mouse: mouse) { own.contains($0) } }
        XCTAssertEqual(first("com.a", "1:2", ["app:com.a", "1:2"]), "app:com.a")
        XCTAssertEqual(first("com.b", "1:2", ["app:com.a", "1:2"]), "1:2")
        XCTAssertEqual(first("com.a", "3:4", ["1:2"]), MouseHome.all)
        XCTAssertEqual(first(nil, nil, ["app:com.a"]), MouseHome.all)
        XCTAssertEqual(MouseHome.bundleID(of: MouseHome.app("com.a")), "com.a")
        XCTAssertNil(MouseHome.bundleID(of: "1133:16500"))
        XCTAssertNil(MouseHome.bundleID(of: MouseHome.all))
    }
}
