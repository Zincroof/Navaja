import XCTest

final class DisplayDownscaleTests: XCTestCase {
    func test1080pPresetsAndAspectRatio() {
        let presets = DisplayDownscaleCore.presets(nativeWidth: 1920, nativeHeight: 1080)
        XCTAssertEqual(presets.map(\.percent), [100, 90, 85, 75, 67])
        let p75 = presets.first { $0.percent == 75 }
        XCTAssertEqual(p75?.width, 2560)
        XCTAssertEqual(p75?.height, 1440)
        // All computed sizes must be even for CoreGraphics modes.
        for p in presets {
            XCTAssertEqual(p.width % 2, 0)
            XCTAssertEqual(p.height % 2, 0)
        }
    }

    func testBackingLimitFilters4KDownscale() {
        // On a 3840×2160 monitor, 2x backing of 3840×2160 is already 7680×4320 (at ceiling),
        // so downscaling below 100% would exceed WindowServer's safe limit.
        let presets = DisplayDownscaleCore.presets(nativeWidth: 3840, nativeHeight: 2160)
        XCTAssertEqual(presets.map(\.percent), [100])
    }

    func testMatchingPercentAndVirtualStops() {
        let stops = DisplayDownscaleCore.virtualStops(nativeWidth: 1920, nativeHeight: 1080)
        XCTAssertEqual(stops.count, 4)
        XCTAssertEqual(
            DisplayDownscaleCore.matchingPercent(nativeWidth: 1920, nativeHeight: 1080, logicalWidth: 2560, logicalHeight: 1440),
            75
        )
        XCTAssertNil(
            DisplayDownscaleCore.matchingPercent(nativeWidth: 1920, nativeHeight: 1080, logicalWidth: 1234, logicalHeight: 567)
        )
    }

    func testStatusSummary() {
        XCTAssertTrue(DisplayDownscaleCore.statusSummary(externalCount: 0, activeCount: 0).contains("Connect"))
        XCTAssertTrue(DisplayDownscaleCore.statusSummary(externalCount: 1, activeCount: 0).contains("external monitor"))
        XCTAssertTrue(DisplayDownscaleCore.statusSummary(externalCount: 2, activeCount: 1).contains("1 external display"))
        XCTAssertTrue(DisplayDownscaleCore.statusSummary(externalCount: 2, activeCount: 2).contains("2 external displays"))
    }
}
