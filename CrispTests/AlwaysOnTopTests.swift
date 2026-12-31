import CoreGraphics
import Foundation
import XCTest

final class AlwaysOnTopTests: XCTestCase {
    func testFilterCandidatesExcludesOwnSystemAndTinyWindows() {
        let raw: [PinnedWindowTarget] = [
            PinnedWindowTarget(windowID: 1, ownerPID: 100, appName: "Navaja", title: "Settings", bounds: CGRect(x: 0, y: 0, width: 500, height: 400)),
            PinnedWindowTarget(windowID: 2, ownerPID: 200, appName: "Dock", title: "", bounds: CGRect(x: 0, y: 0, width: 1440, height: 60)),
            PinnedWindowTarget(windowID: 3, ownerPID: 300, appName: "Safari", title: "Tiny", bounds: CGRect(x: 0, y: 0, width: 50, height: 40)),
            PinnedWindowTarget(windowID: 4, ownerPID: 300, appName: "Safari", title: "Docs", bounds: CGRect(x: 10, y: 10, width: 1200, height: 800)),
            PinnedWindowTarget(windowID: 5, ownerPID: 400, appName: "Terminal", title: "zsh", bounds: CGRect(x: 20, y: 20, width: 700, height: 500))
        ]
        let filtered = AlwaysOnTopCore.filterCandidates(raw, ownPID: 100)
        XCTAssertEqual(filtered.map(\.windowID), [4, 5])
        XCTAssertEqual(filtered[0].displayLabel, "Safari — Docs")
    }

    func testClosedWindows() {
        let pinned = [1, 2].map { PinnedWindowTarget(windowID: CGWindowID($0), ownerPID: 1, appName: "A", title: "", bounds: .zero) }
        XCTAssertEqual(AlwaysOnTopCore.closedWindows(pinned: pinned, existing: [2, 9]).map(\.windowID), [1])
        XCTAssertTrue(AlwaysOnTopCore.closedWindows(pinned: pinned, existing: []).isEmpty)
    }

    func testPanelFramePreservesBoundsAndStaggers() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let first = AlwaysOnTopCore.panelFrame(for: CGSize(width: 1600, height: 900), visibleScreen: screen, existingCount: 0)
        let second = AlwaysOnTopCore.panelFrame(for: CGSize(width: 1600, height: 900), visibleScreen: screen, existingCount: 1)

        XCTAssertLessThanOrEqual(first.width, 440)
        XCTAssertGreaterThanOrEqual(first.width, 180)
        XCTAssertTrue(screen.contains(first))
        XCTAssertTrue(screen.contains(second))
        XCTAssertNotEqual(first.origin, second.origin)
    }

    func testClampingAndConfigCodable() throws {
        XCTAssertEqual(AlwaysOnTopCore.clampedOpacity(0.05), 0.25)
        XCTAssertEqual(AlwaysOnTopCore.clampedOpacity(1.5), 1.0)
        XCTAssertEqual(AlwaysOnTopCore.clampedFPS(2), 10)
        XCTAssertEqual(AlwaysOnTopCore.clampedFPS(120), 60)

        let cfg = AlwaysOnTopConfig(mode: .focusRaise, opacity: 0.85, clickThrough: true, showOnAllSpaces: false, showBorder: false, fps: 24)
        let decoded = try JSONDecoder().decode(AlwaysOnTopConfig.self, from: JSONEncoder().encode(cfg))
        XCTAssertEqual(decoded, cfg)
    }

    func testBestMatchingWindowIndexPrefersTitleAndBounds() {
        let targetBounds = CGRect(x: 100, y: 100, width: 800, height: 600)
        // Untitled windows matched by bounds proximity instead of blindly picking index 0.
        let untitledCandidates: [(title: String, bounds: CGRect?)] = [
            (title: "", bounds: CGRect(x: 900, y: 500, width: 400, height: 300)),
            (title: "", bounds: CGRect(x: 102, y: 100, width: 800, height: 600))
        ]
        XCTAssertEqual(
            AlwaysOnTopCore.bestMatchingWindowIndex(targetTitle: "", targetBounds: targetBounds, candidates: untitledCandidates),
            1
        )

        // Exact title + bounds beats title mismatch.
        let titledCandidates: [(title: String, bounds: CGRect?)] = [
            (title: "Other", bounds: targetBounds),
            (title: "Docs", bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        ]
        XCTAssertEqual(
            AlwaysOnTopCore.bestMatchingWindowIndex(targetTitle: "Docs", targetBounds: targetBounds, candidates: titledCandidates),
            1
        )
    }
}
