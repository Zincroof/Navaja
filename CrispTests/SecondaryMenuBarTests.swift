import CoreGraphics
import XCTest

final class SecondaryMenuBarTests: XCTestCase {
    func testItemsFilterToRunningAppsAndKeepSystemItemsSorted() {
        let hidden: [String: String] = [
            "com.spotify.client": "Spotify",
            "com.apple.Notes": "Notes",
            "com.closed.app": "Closed App",
            "system:6": "Wi-Fi",
            "system:0": "Battery"
        ]
        let running: Set<String> = ["com.spotify.client", "com.apple.Notes"]

        let items = SecondaryMenuBarCore.items(from: hidden, runningBundleIDs: running)
        XCTAssertEqual(items.map(\.id), ["com.apple.Notes", "com.spotify.client", "system:0", "system:6"])
        XCTAssertFalse(items[0].isSystem)
        XCTAssertTrue(items[2].isSystem)
        XCTAssertEqual(items[2].symbol, "battery.100percent")
        XCTAssertNotNil(items[2].systemSettingsURL)
    }

    func testPanelFrameSitsDirectlyBelowMenuBarAndClampsToScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = CGRect(x: 0, y: 40, width: 1440, height: 836) // 24pt menu bar at top

        let frame = SecondaryMenuBarCore.panelFrame(itemCount: 4, screenFrame: screen, visibleFrame: visible)
        XCTAssertEqual(frame.height, SecondaryMenuBarCore.barHeight)
        XCTAssertEqual(frame.maxY, visible.maxY - SecondaryMenuBarCore.verticalGap)
        XCTAssertGreaterThanOrEqual(frame.minX, visible.minX + 12)
        XCTAssertLessThanOrEqual(frame.maxX, visible.maxX - 12)

        // Very large item count clamps width cleanly inside visibleFrame.
        let wide = SecondaryMenuBarCore.panelFrame(itemCount: 80, screenFrame: screen, visibleFrame: visible)
        XCTAssertLessThanOrEqual(wide.width, visible.width - 24)
        XCTAssertGreaterThanOrEqual(wide.minX, visible.minX + 12)
    }

    func testSystemIconMetadataCoversKnownIDs() {
        for id in ["system:0", "system:1", "system:3", "system:4", "system:5", "system:6", "system:7"] {
            XCTAssertFalse(SecondaryMenuBarCore.symbol(for: id).isEmpty)
            XCTAssertNotNil(SecondaryMenuBarCore.systemSettingsURL(for: id))
        }
        XCTAssertEqual(SecondaryMenuBarCore.symbol(for: "system:99"), "menubar.rectangle")
        XCTAssertNil(SecondaryMenuBarCore.systemSettingsURL(for: "system:99"))
    }
}
