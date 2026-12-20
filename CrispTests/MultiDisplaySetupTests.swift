import XCTest

final class MultiDisplaySetupTests: XCTestCase {
    func testMenuBarOptionMatchesSystemSettingsOrder() {
        XCTAssertEqual(MenuBarVisibility(onDesktop: false, inFullScreen: false).autoHideOption, 0)
        XCTAssertEqual(MenuBarVisibility(onDesktop: false, inFullScreen: true).autoHideOption, 1)
        XCTAssertEqual(MenuBarVisibility(onDesktop: true, inFullScreen: false).autoHideOption, 2)
        XCTAssertEqual(MenuBarVisibility(onDesktop: true, inFullScreen: true).autoHideOption, 3)
    }

    func testEachSetupIsFoundAgainFromItsOwnSettings() {
        for setup in MultiDisplaySetup.allCases {
            XCTAssertEqual(MultiDisplaySetup.matching(separateSpaces: setup.separateSpaces, menuBar: setup.menuBar), setup)
        }
        XCTAssertNil(MultiDisplaySetup.matching(separateSpaces: true, menuBar: .init(onDesktop: false, inFullScreen: false)))
    }
}
