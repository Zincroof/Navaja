import Foundation
import XCTest

final class FeatureCatalogTests: XCTestCase {
    func testAllSuiteFeatureIDsExistInCatalog() {
        for suite in FeatureCatalog.suites {
            for id in suite.featureIDs {
                XCTAssertTrue(
                    FeatureCatalog.knownIDs.contains(id),
                    "Suite \(suite.id) references unknown feature ID: \(id)"
                )
            }
        }
    }

    func testFeatureIDsAreUnique() {
        XCTAssertEqual(FeatureCatalog.features.count, FeatureCatalog.knownIDs.count)
    }

    func testParseConfigureURLFiltersAndDeduplicates() throws {
        let url = try XCTUnwrap(URL(string: "navaja://configure?enable=displays,dns-picker,displays,unknown-id,Terminal-Themes"))
        let req = try XCTUnwrap(FeatureCatalog.parseConfigureURL(url))
        XCTAssertEqual(req.enabledIDs, ["displays", "dns-picker", "terminal-themes"])
        XCTAssertEqual(req.ignoredIDs, ["unknown-id"])
        XCTAssertNil(req.suiteID)
    }

    func testParseConfigureURLWithSuite() throws {
        let url = try XCTUnwrap(URL(string: "navaja://configure?suite=developer"))
        let req = try XCTUnwrap(FeatureCatalog.parseConfigureURL(url))
        XCTAssertEqual(req.suiteID, "developer")
        XCTAssertTrue(req.enabledIDs.contains("artifact-purger"))
        XCTAssertTrue(req.enabledIDs.contains("terminal-themes"))
        XCTAssertTrue(req.ignoredIDs.isEmpty)
    }

    func testParseConfigureURLRejectsWrongSchemeOrHost() throws {
        XCTAssertNil(FeatureCatalog.parseConfigureURL(try XCTUnwrap(URL(string: "https://navaja.ca/configure?enable=displays"))))
        XCTAssertNil(FeatureCatalog.parseConfigureURL(try XCTUnwrap(URL(string: "navaja://other?enable=displays"))))
        XCTAssertNil(FeatureCatalog.parseConfigureURL(try XCTUnwrap(URL(string: "navaja://configure"))))
    }

    func testMakeConfigureURLRoundTrips() throws {
        let url = try XCTUnwrap(FeatureCatalog.makeConfigureURL(enable: ["displays", "tracker-zapper", "invalid"]))
        let req = try XCTUnwrap(FeatureCatalog.parseConfigureURL(url))
        XCTAssertEqual(req.enabledIDs, ["displays", "tracker-zapper"])
        XCTAssertTrue(req.ignoredIDs.isEmpty)
    }
}
