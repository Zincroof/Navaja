import XCTest

final class TweaksTests: XCTestCase {
    func testMusicIsBlockedOnlyWhenNobodyOpenedIt() {
        XCTAssertTrue(TweaksCore.openedByItself(sinceClick: 60, sinceKey: 90, sinceMediaKey: 0.5))
        XCTAssertTrue(TweaksCore.openedByItself(sinceClick: 60, sinceKey: 90, sinceMediaKey: 500))  // headphones send no key
        XCTAssertFalse(TweaksCore.openedByItself(sinceClick: 0.4, sinceKey: 90, sinceMediaKey: 0.4))  // the Dock
        XCTAssertFalse(TweaksCore.openedByItself(sinceClick: 60, sinceKey: 0.6, sinceMediaKey: 60))  // Spotlight
        XCTAssertTrue(TweaksCore.openedByItself(sinceClick: 60, sinceKey: 2.5, sinceMediaKey: 0.4))  // play key while typing
    }

    func testQuitNeedsASecondPressInTheSameApp() {
        var quit = TweaksCore.QuitGuard()
        XCTAssertEqual(quit.press("q", app: 1, now: 10), .warn)
        quit.release("q")
        XCTAssertEqual(quit.press("q", app: 2, now: 10.5), .warn)
        quit.release("q")
        XCTAssertEqual(quit.press("w", app: 2, now: 11), .warn)
        quit.release("w")
        XCTAssertEqual(quit.press("w", app: 2, now: 11.4), .pass)
        quit.release("w")
        XCTAssertEqual(quit.press("w", app: 2, now: 11.6), .warn)
        quit.release("w")
        XCTAssertEqual(quit.press("w", app: 2, now: 14), .warn)
    }

    func testHoldingQuitsOnceAndNeverTheNextApp() {
        var quit = TweaksCore.QuitGuard()
        XCTAssertEqual(quit.press("q", app: 1, now: 0), .warn)
        XCTAssertEqual(quit.repeated("q", now: 0.3), .swallow)
        XCTAssertEqual(quit.repeated("q", now: 0.7), .pass)
        XCTAssertEqual(quit.repeated("q", now: 0.8), .swallow)
        XCTAssertEqual(quit.repeated("q", now: 5), .swallow)
        XCTAssertNil(quit.repeated("a", now: 5))
        quit.release("a")
        XCTAssertEqual(quit.repeated("q", now: 5.5), .swallow)
        quit.release("q")
        XCTAssertNil(quit.repeated("q", now: 6))
        XCTAssertEqual(quit.press("q", app: 2, now: 6), .warn)
        XCTAssertEqual(quit.press("q", app: 2, now: 6.3), .pass)
        XCTAssertEqual(quit.repeated("q", now: 7), .swallow)
    }

    func testFinderMovesOnlyWhatWasCut() {
        func key(_ name: String, command: Bool = true, others: Bool = false, clipboard: Int = 5, cut: Int? = nil) -> TweaksCore.FinderKey {
            TweaksCore.finderKey(name, command: command, otherModifiers: others, clipboard: clipboard, cut: cut, cuts: true, renames: true)
        }
        XCTAssertEqual(key("x"), .cut)
        XCTAssertEqual(key("v"), .none)
        XCTAssertEqual(key("v", cut: 5), .move)
        XCTAssertEqual(key("v", clipboard: 6, cut: 5), .none)  // something else was copied since
        XCTAssertEqual(key("v", others: true, cut: 5), .none)
        XCTAssertEqual(key("f2", command: false), .rename)
        XCTAssertEqual(key("f2"), .none)
        XCTAssertEqual(TweaksCore.finderKey("x", command: true, otherModifiers: false, clipboard: 1, cut: nil, cuts: false, renames: true), .none)
    }

    func testWindowButtonsAndFilling() {
        let window = CGRect(x: 100, y: 50, width: 800, height: 600)
        XCTAssertTrue(TweaksCore.isNearWindowButtons(CGPoint(x: 160, y: 64), window: window))
        XCTAssertFalse(TweaksCore.isNearWindowButtons(CGPoint(x: 500, y: 64), window: window))
        XCTAssertTrue(TweaksCore.isFilled(CGRect(x: 0, y: 30, width: 1500, height: 900), target: CGRect(x: 0, y: 32, width: 1512, height: 910)))
        XCTAssertFalse(TweaksCore.isFilled(window, target: CGRect(x: 0, y: 32, width: 1512, height: 910)))
    }

    func testBluetoothStaysOnForAKeyboard() {
        XCTAssertTrue(TweaksCore.turnsBluetoothOff(isOn: true, hasKeyboardOrMouse: false, evenWithKeyboard: false))
        XCTAssertFalse(TweaksCore.turnsBluetoothOff(isOn: true, hasKeyboardOrMouse: true, evenWithKeyboard: false))
        XCTAssertTrue(TweaksCore.turnsBluetoothOff(isOn: true, hasKeyboardOrMouse: true, evenWithKeyboard: true))
        XCTAssertFalse(TweaksCore.turnsBluetoothOff(isOn: false, hasKeyboardOrMouse: false, evenWithKeyboard: true))
    }
}
