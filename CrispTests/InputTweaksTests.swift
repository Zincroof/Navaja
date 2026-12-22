import CoreGraphics
import XCTest

final class InputTweaksTests: XCTestCase {
    // MARK: Scrolling

    func testOldScrollSettingsStillLoad() throws {
        let saved = Data(#"{"reversed":true,"smooth":true,"glide":0.2,"distance":1.5}"#.utf8)
        let settings = try JSONDecoder().decode(ScrollSettings.self, from: saved)
        XCTAssertEqual(settings, ScrollSettings(reversed: true, smooth: true, glide: 0.2, distance: 1.5))
        var new = settings
        (new.even, new.lines, new.sidewaysKey) = (true, 5, .option)
        XCTAssertEqual(try JSONDecoder().decode(ScrollSettings.self, from: JSONEncoder().encode(new)), new)
    }

    func testEvenStepsAreTheSameAtAnySpeed() {
        let settings = ScrollSettings(even: true, lines: 4)
        for step in [WheelStep(lines: 1, points: 1, exact: 0.1), WheelStep(lines: 30, points: 300, exact: 30), WheelStep(lines: 0, points: 0, exact: 0.1)] {
            XCTAssertEqual(WheelStep.turned(down: step, across: WheelStep(), by: settings, sideways: false).down, WheelStep(lines: 4, points: 40, exact: 4))
        }
        let up = WheelStep(lines: -2, points: -20, exact: -2)
        XCTAssertEqual(WheelStep.turned(down: up, across: WheelStep(), by: settings, sideways: false).down.lines, -4)
        XCTAssertEqual(WheelStep.turned(down: up, across: WheelStep(), by: ScrollSettings(reversed: true, even: true, lines: 4), sideways: false).down.lines, 4)
        XCTAssertTrue(WheelStep.turned(down: up, across: WheelStep(), by: settings, sideways: false).across.isZero)
    }

    func testSidewaysMovesTheWheelAcross() {
        let step = WheelStep(lines: 2, points: 20, exact: 2), settings = ScrollSettings(sidewaysKey: .option)
        let turned = WheelStep.turned(down: step, across: WheelStep(), by: settings, sideways: true)
        XCTAssertEqual(turned.across, step)
        XCTAssertTrue(turned.down.isZero)
        XCTAssertEqual(WheelStep.turned(down: step, across: WheelStep(), by: settings, sideways: false).down, step)
        XCTAssertTrue(settings.isActive)
    }

    // MARK: Buttons

    func testOldButtonsStillLoad() throws {
        let saved = Data(#"[3,"copy",2,"missionControl"]"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode([MouseButton: MouseButtonAction].self, from: saved), [.back: .copy, .middle: .missionControl])
        let more: [MouseButton: MouseButtonAction] = [MouseButton(rawValue: 7): .shortcut]
        XCTAssertEqual(try JSONDecoder().decode([MouseButton: MouseButtonAction].self, from: JSONEncoder().encode(more)), more)
    }

    func testMoreButtonsAndDrags() {
        let actions: [MouseButton: MouseButtonAction] = [MouseButton(rawValue: 7): .shortcut, .middle: .gestures, MouseButton(rawValue: 0): .copy]
        XCTAssertEqual(MouseButtonVerdict.of(button: 7, isPress: true, actions: actions), .perform(.shortcut))
        XCTAssertEqual(MouseButtonVerdict.of(button: 7, isPress: false, actions: actions), .swallow)
        XCTAssertEqual(MouseButtonVerdict.of(button: 2, isPress: true, actions: actions), .follow)
        XCTAssertEqual(MouseButtonVerdict.of(button: 0, isPress: true, actions: actions), .pass)  // never the left button
    }

    func testDragDirections() {
        XCTAssertNil(MouseButtonSlot.drag(20, 10))
        XCTAssertNil(MouseButtonSlot.drag(50, 45))  // neither one way nor the other
        XCTAssertEqual(MouseButtonSlot.drag(-60, 5), .left)
        XCTAssertEqual(MouseButtonSlot.drag(60, 5), .right)
        XCTAssertEqual(MouseButtonSlot.drag(0, -41), .up)
        XCTAssertEqual(MouseButtonSlot.drag(3, 41), .down)
    }

    func testButtonExtrasAreSaved() throws {
        var extra = MouseButtonExtra()
        extra.shortcuts[.click] = KeyboardShortcut(keyCode: 96, nsModifierFlags: 0, keyLabel: "F5", anyKey: true)
        extra.drags[.up] = .copy
        XCTAssertNotNil(extra.shortcuts[.click])
        XCTAssertEqual(try JSONDecoder().decode(MouseButtonExtra.self, from: JSONEncoder().encode(extra)), extra)
        XCTAssertNil(KeyboardShortcut(keyCode: 96, nsModifierFlags: 0, keyLabel: "F5"))
    }

    // MARK: Keys

    func testDoubleLetters() {
        let ms: UInt64 = 1_000_000
        var filter = KeyTweaksCore.RepeatFilter()
        XCTAssertTrue(filter.press(0, at: 100 * ms, isRepeat: false, limit: 40))
        XCTAssertTrue(filter.release(0, at: 150 * ms))
        XCTAssertFalse(filter.press(0, at: 160 * ms, isRepeat: false, limit: 40))  // the switch bounced
        XCTAssertFalse(filter.release(0, at: 170 * ms))
        XCTAssertTrue(filter.press(1, at: 171 * ms, isRepeat: false, limit: 40))   // another key
        XCTAssertTrue(filter.press(0, at: 250 * ms, isRepeat: false, limit: 40))   // a real double letter
        XCTAssertTrue(filter.release(0, at: 300 * ms))
    }

    func testAHeldKeyStillRepeatsAfterABounce() {
        let ms: UInt64 = 1_000_000
        var filter = KeyTweaksCore.RepeatFilter()
        _ = filter.press(0, at: 0, isRepeat: false, limit: 40)
        _ = filter.release(0, at: 5 * ms)
        XCTAssertFalse(filter.press(0, at: 8 * ms, isRepeat: false, limit: 40))
        XCTAssertTrue(filter.press(0, at: 500 * ms, isRepeat: true, limit: 40))
        XCTAssertTrue(filter.release(0, at: 900 * ms))
    }

    func testSuperKey() {
        var key = KeyTweaksCore.SuperKey()
        XCTAssertFalse(key.covers(now: 0))
        key.press(now: 1)
        XCTAssertTrue(key.release(now: 1.2))    // alone
        key.press(now: 2)
        XCTAssertTrue(key.covers(now: 2.1))
        XCTAssertFalse(key.release(now: 2.2))   // used
        key.press(now: 3)
        XCTAssertFalse(key.release(now: 4))     // held too long
        key.press(now: 5)
        XCTAssertFalse(key.covers(now: 16))     // its release never came
        XCTAssertFalse(key.covers(now: 16.1))
    }

    func testCapsLockKeepsOtherChangedKeys() {
        let other = [KeyTweaksCore.source: 1, KeyTweaksCore.destination: 2]
        let added = KeyTweaksCore.adding(to: [other])
        XCTAssertEqual(added?.count, 2)
        XCTAssertEqual(added.flatMap(KeyTweaksCore.adding), added)
        XCTAssertEqual(added.map(KeyTweaksCore.removing), [other])
        let taken = [KeyTweaksCore.source: KeyTweaksCore.capsLock, KeyTweaksCore.destination: 9]
        XCTAssertNil(KeyTweaksCore.adding(to: [taken]))
        XCTAssertEqual(KeyTweaksCore.removing(from: [taken]), [taken])
    }

    // MARK: Focus

    func testWindowUnderThePointer() {
        func window(_ id: CGWindowID, _ pid: pid_t, _ layer: Int, _ frame: CGRect) -> FocusFollowsCore.Window { .init(id: id, pid: pid, layer: layer, frame: frame) }
        let left = window(1, 10, 0, .init(x: 0, y: 0, width: 100, height: 100)), right = window(2, 20, 0, .init(x: 50, y: 0, width: 150, height: 100))
        let point = CGPoint(x: 75, y: 50), all = CGRect(x: 0, y: 0, width: 200, height: 100)
        func target(_ windows: [FocusFollowsCore.Window]) -> CGWindowID? { FocusFollowsCore.target(at: point, in: windows, own: 99, screen: all)?.id }
        XCTAssertEqual(target([left, right]), 1)
        XCTAssertEqual(target([right, left]), 2)
        XCTAssertEqual(target([window(3, 99, 25, all), left]), 1)  // our own dimming
        XCTAssertEqual(target([window(3, 30, 20, all), left]), 1)  // the Dock's see-through window
        XCTAssertNil(target([window(3, 99, 0, all), left]))        // our own settings
        XCTAssertNil(target([window(3, 30, 25, .init(x: 0, y: 0, width: 200, height: 60)), left]))  // a panel
        XCTAssertNil(target([window(3, 30, 101, .init(x: 180, y: 0, width: 20, height: 20)), left]))  // an open menu
        XCTAssertNil(FocusFollowsCore.target(at: CGPoint(x: 500, y: 500), in: [left], own: 99, screen: all))
    }
}
