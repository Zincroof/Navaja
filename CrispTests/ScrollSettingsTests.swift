import XCTest

final class ScrollSettingsTests: XCTestCase {
    private func run(_ smoother: inout ScrollSmoother, glide: Double = 0.45, rate: Double = 120) -> (pixels: Int, steps: Int) {
        var pixels = 0, steps = 0
        while smoother.remaining != 0, steps < 5000 {
            pixels += Int(smoother.step(seconds: 1 / rate, glide: glide))
            steps += 1
        }
        return (pixels, steps)
    }

    func testAllOfTheDistanceArrives() {
        for distance in [1.0, 30, -90, 700] {
            for rate in [60.0, 120] {
                var smoother = ScrollSmoother()
                smoother.add(distance)
                XCTAssertEqual(run(&smoother, rate: rate).pixels, Int(distance))
            }
        }
    }

    func testItEnds() {
        var smoother = ScrollSmoother()
        smoother.add(120)
        XCTAssertLessThan(run(&smoother, glide: 1).steps, 240)  // two seconds at 120 Hz
    }

    func testTurningBackDropsTheRest() {
        var smoother = ScrollSmoother()
        smoother.add(300)
        _ = smoother.step(seconds: 1 / 120, glide: 0.5)
        smoother.add(-30)
        XCTAssertEqual(smoother.remaining, -30)
    }

    func testOwnButtonBeatsTheSharedOne() {
        let shared: [MouseButton: MouseButtonAction] = [.back: .copy, .forward: .paste]
        let own: [MouseButton: MouseButtonAction] = [.back: .standard]
        XCTAssertEqual(MouseButtonVerdict.of(button: 3, isPress: true, actions: shared.merging(own) { $1 }), .pass)
        XCTAssertEqual(MouseButtonVerdict.of(button: 4, isPress: true, actions: shared.merging(own) { $1 }), .perform(.paste))
    }
}
