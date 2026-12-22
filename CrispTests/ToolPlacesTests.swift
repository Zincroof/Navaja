import XCTest

final class ToolPlacesTests: XCTestCase {
    func testEveryFinishedToolIsOnOnePage() {
        let placed = ToolPlaces.pages.flatMap(\.tools)
        XCTAssertEqual(placed.count, Set(placed).count)
        XCTAssertEqual(Set(placed), Set(FeatureCatalog.features.filter(\.shipped).map(\.id)))
        XCTAssertTrue(ToolPlaces.alwaysShown.isSubset(of: placed))
        XCTAssertTrue(ToolPlaces.toolPages.isSubset(of: ToolPlaces.pages.map(\.page)))
        XCTAssertEqual(ToolPlaces.page(of: "camera-mirror"), "everyday")
    }

    func testSearch() {
        XCTAssertEqual(ToolPlaces.search("camera mir").first?.id, "camera-mirror")
        XCTAssertEqual(ToolPlaces.search("Color picker").map(\.id), ["color-dropper"])
        XCTAssertEqual(ToolPlaces.search("clip").first?.id, "clipboard")
        XCTAssertTrue(ToolPlaces.search("ocr").contains { $0.id == "text-extractor" })
        XCTAssertTrue(ToolPlaces.search("  ").isEmpty)
        XCTAssertTrue(ToolPlaces.search("firewall").isEmpty)
    }
}
