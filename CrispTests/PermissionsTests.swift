import XCTest

final class PermissionsTests: XCTestCase {
    private func entry(_ kind: PermissionKind, _ state: PermissionGrantState, active: Bool) -> PermissionEntry {
        PermissionEntry(kind: kind, state: state, tools: [PermissionToolUsage(id: "t", name: "Tool", isActive: active)])
    }

    func testClassifiesAllFourBuckets() {
        let summary = PermissionsSummary.classify([
            entry(.accessibility, .notRequested, active: true),
            entry(.camera, .denied, active: true),
            entry(.screenRecording, .granted, active: false),
            entry(.bluetooth, .granted, active: true),
            entry(.systemAudio, .systemManaged, active: true),
            entry(.location, .notRequested, active: false),
        ])
        XCTAssertEqual(summary.missingForActiveTools.map(\.kind), [.accessibility, .camera])
        XCTAssertEqual(summary.grantedButUnused.map(\.kind), [.screenRecording])
        XCTAssertEqual(summary.activeAndGranted.map(\.kind), [.bluetooth, .systemAudio])
        XCTAssertEqual(summary.notNeeded.map(\.kind), [.location])
    }

    func testGrantedPermissionBecomesUnusedWhenToolsTurnOff() {
        let on = PermissionsSummary.classify([entry(.camera, .granted, active: true)])
        XCTAssertTrue(on.grantedButUnused.isEmpty)
        let off = PermissionsSummary.classify([entry(.camera, .granted, active: false)])
        XCTAssertEqual(off.grantedButUnused.map(\.kind), [.camera])
    }

    func testEveryKindHasTextAndAValidSettingsLink() {
        for kind in PermissionKind.allCases {
            XCTAssertFalse(kind.title.isEmpty)
            XCTAssertFalse(kind.symbol.isEmpty)
            XCTAssertFalse(kind.whyNeeded.isEmpty)
            XCTAssertNotNil(URL(string: kind.settingsURLString), kind.rawValue)
        }
    }
}
