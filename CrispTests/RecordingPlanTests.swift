import XCTest

final class RecordingPlanTests: XCTestCase {
    func testPixelsAreEvenAndNotTooMany() {
        func pixels(_ w: Double, _ h: Double, _ scale: Double) -> [Int] { let p = RecordingPlan.pixels(CGSize(width: w, height: h), scale: scale); return [p.width, p.height] }
        XCTAssertEqual(pixels(1728, 1117, 2), [3456, 2234])
        XCTAssertEqual(pixels(301, 201, 1), [300, 200])
        XCTAssertEqual(pixels(0, 0, 2), [2, 2])
        XCTAssertEqual(pixels(10_000, 5000, 2), [8192, 4096])
        XCTAssertFalse(RecordingPlan.usesHEVC((3840, 2160)))
        XCTAssertTrue(RecordingPlan.usesHEVC((5120, 2880)))
        XCTAssertEqual(RecordingPlan.bitRate((100, 100), framesPerSecond: 30), 2_000_000)
        XCTAssertEqual(RecordingPlan.bitRate((8192, 4096), framesPerSecond: 60), 60_000_000)
    }

    func testAreaOnItsDisplay() {
        let second = CGRect(x: 1728, y: -200, width: 1920, height: 1080)
        XCTAssertEqual(RecordingPlan.onDisplay(CGRect(x: 1828, y: 780, width: 300, height: 100), screen: second), CGRect(x: 100, y: 0, width: 300, height: 100))
        XCTAssertEqual(RecordingPlan.onDisplay(CGRect(x: 1700, y: -300, width: 128, height: 200), screen: second), CGRect(x: 0, y: 980, width: 100, height: 100))
        XCTAssertEqual(RecordingPlan.onDisplay(CGRect(x: 0, y: 0, width: 10, height: 10), screen: second), .zero)
        XCTAssertEqual(RecordingPlan.between(CGPoint(x: 9, y: 2), CGPoint(x: 1, y: 7)), CGRect(x: 1, y: 2, width: 8, height: 5))
    }

    func testFileName() {
        XCTAssertEqual(RecordingPlan.fileName(Date(timeIntervalSince1970: 0), timeZone: TimeZone(identifier: "UTC")!), "Navaja Recording 1970-01-01 at 00.00.00.mp4")
    }

    func testGIF() throws {
        let plan = try XCTUnwrap(GIFPlan(from: 2, to: 4, framesPerSecond: 10))
        XCTAssertEqual(plan.times.count, 20)
        XCTAssertEqual(plan.delay, 0.1)
        XCTAssertEqual(plan.times[19], 3.9, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(GIFPlan(from: 0, to: 0.01, framesPerSecond: 15)).times, [0])
        XCTAssertEqual(try XCTUnwrap(GIFPlan(from: 0, to: 1, framesPerSecond: 15)).delay, 0.07)
        XCTAssertNil(GIFPlan(from: 3, to: 3, framesPerSecond: 10))
        XCTAssertNil(GIFPlan(from: 0, to: 61, framesPerSecond: 10))
        XCTAssertNotNil(GIFPlan(from: 0, to: 60, framesPerSecond: 10))
        XCTAssertEqual(GIFPlan.longest(framesPerSecond: 10), 60)
    }

    func testOptionsFromAFile() throws {
        var options = RecordingOptions()
        options.framesPerSecond = 9999
        XCTAssertEqual(options.checked.framesPerSecond, 30)
        XCTAssertFalse(options.hasMicrophone || options.hasSound || options.showsKeys)
    }
}
