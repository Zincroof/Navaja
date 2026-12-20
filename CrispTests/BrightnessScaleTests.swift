import XCTest

final class BrightnessScaleTests: XCTestCase {
    private let scales = [
        BrightnessScale(max: 100, isBuiltin: true, extraDim: true), BrightnessScale(max: 200, isBuiltin: true, extraDim: true),
        BrightnessScale(max: 100, isBuiltin: false, extraDim: true), BrightnessScale(max: 100, isBuiltin: true, extraDim: false)
    ]

    func testWithoutExtraDimItIsThePlainPercentage() {
        XCTAssertEqual(scales[3].position(.init(brightness: 50, dim: 0)), 0.5)
        XCTAssertEqual(scales[3].position(.init(brightness: 3, dim: 0)), 0.03)
    }

    func testEndsAndJoin() {
        let scale = scales[0]
        XCTAssertEqual(scale.position(.init(brightness: 100, dim: 0)), 1)
        XCTAssertEqual(scale.position(.init(brightness: 6.25, dim: 0)), scale.dimShare)
        XCTAssertEqual(scale.position(.init(brightness: 6.25, dim: 1)), 0)
        XCTAssertEqual(scale.position(.init(brightness: 0, dim: 0)), 0)
        XCTAssertEqual(scale.dimShare, 4.0 / 19, accuracy: 0.0001)
    }

    func testPointAndPositionAgreeAndOnlyRise() {
        for scale in scales {
            var last = -1.0
            for step in 0...100 {
                let point = scale.point(at: Double(step) / 100)
                let back = scale.position(point)
                XCTAssertEqual(back, Double(step) / 100, accuracy: 0.0001)
                XCTAssertLessThan(last, back)
                last = back
            }
        }
    }

    func testNativeMarks() {
        XCTAssertEqual(scales[0].nativeMarks, [scales[0].dimShare])
        XCTAssertEqual(scales[3].nativeMarks, [])
        XCTAssertEqual(scales[1].nativeMarks.count, 2)
        XCTAssertEqual(scales[1].point(at: scales[1].nativeMarks[0]).brightness, 6.25, accuracy: 0.0001)
        XCTAssertEqual(scales[1].point(at: scales[1].nativeMarks[1]).brightness, 100, accuracy: 0.0001)
    }

    func testFinerKeySteps() {
        XCTAssertEqual(BrightnessKeySteps.next(from: 50, up: true, stops: 32), 53.125, accuracy: 0.0001)
        XCTAssertEqual(BrightnessKeySteps.next(from: 50, up: false, stops: 64), 48.4375, accuracy: 0.0001)
        XCTAssertEqual(ExtraDimMath.next(level: 0, up: false, brightness: 6.25, isBuiltin: true, stops: 32)!, 1.0 / 16, accuracy: 0.0001)
        XCTAssertEqual(ExtraDimMath.next(level: 0.5, up: true, brightness: 6.25, isBuiltin: true, stops: 16)!, 3.0 / 8, accuracy: 0.0001)
    }
}
