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
}
