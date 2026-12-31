import Foundation
import XCTest

final class FamilyModeTests: XCTestCase {
    func testPINHashAndVerify() {
        let salt = Data([1, 2, 3, 4, 5, 6, 7, 8])
        guard let stored = FamilyModeCore.hashPIN("4321", salt: salt) else {
            return XCTFail("Expected valid PIN hash")
        }
        XCTAssertTrue(stored.contains(":"))
        XCTAssertFalse(stored.contains("4321"))
        XCTAssertTrue(FamilyModeCore.verifyPIN("4321", against: stored))
        XCTAssertFalse(FamilyModeCore.verifyPIN("1234", against: stored))
        XCTAssertNil(FamilyModeCore.hashPIN("12"))
        XCTAssertFalse(FamilyModeCore.verifyPIN("4321", against: "malformed"))
    }

    func testWrongPINsWaitLongerEachTime() {
        XCTAssertEqual(FamilyModeCore.pinWait(lockouts: 0), 30)
        XCTAssertEqual(FamilyModeCore.pinWait(lockouts: 2), 120)
        XCTAssertEqual(FamilyModeCore.pinWait(lockouts: 5000), 900)
    }

    func testRandomSaltsProduceDifferentHashes() {
        let h1 = FamilyModeCore.hashPIN("2468")
        let h2 = FamilyModeCore.hashPIN("2468")
        XCTAssertNotNil(h1)
        XCTAssertNotNil(h2)
        XCTAssertNotEqual(h1, h2)
    }

    func testSanitizedNextDNSID() {
        XCTAssertEqual(FamilyModeCore.sanitizedNextDNSID("  AbC123 "), "abc123")
        XCTAssertNil(FamilyModeCore.sanitizedNextDNSID("a1"))
        XCTAssertNil(FamilyModeCore.sanitizedNextDNSID("abc<script>"))
        XCTAssertNil(FamilyModeCore.sanitizedNextDNSID("a1b2c3d4e5f6g7"))
        XCTAssertNil(FamilyModeCore.sanitizedNextDNSID("аbc123")) // Cyrillic lookalike 'а'
    }

    func testMobileConfigGenerationCloudflareAndNextDNS() throws {
        let cfData = try FamilyModeCore.generateMobileConfig(preset: .cloudflareFamily, disallowRemoval: true)
        let cfPlist = try XCTUnwrap(PropertyListSerialization.propertyList(from: cfData, format: nil) as? [String: Any])
        XCTAssertEqual(cfPlist["PayloadRemovalDisallowed"] as? Bool, true)
        let content = try XCTUnwrap(cfPlist["PayloadContent"] as? [[String: Any]])
        let settings = try XCTUnwrap(content.first?["DNSSettings"] as? [String: Any])
        XCTAssertEqual(settings["ServerURL"] as? String, "https://family.cloudflare-dns.com/dns-query")
        XCTAssertEqual(settings["ServerAddresses"] as? [String], ["1.1.1.3", "1.0.0.3"])

        let nextData = try FamilyModeCore.generateMobileConfig(preset: .nextDNS, nextDNSID: "Ab12Cd", disallowRemoval: false)
        let nextPlist = try XCTUnwrap(PropertyListSerialization.propertyList(from: nextData, format: nil) as? [String: Any])
        XCTAssertEqual(nextPlist["PayloadRemovalDisallowed"] as? Bool, false)
        let nextContent = try XCTUnwrap(nextPlist["PayloadContent"] as? [[String: Any]])
        let nextSettings = try XCTUnwrap(nextContent.first?["DNSSettings"] as? [String: Any])
        XCTAssertEqual(nextSettings["ServerURL"] as? String, "https://dns.nextdns.io/ab12cd")

        XCTAssertThrowsError(try FamilyModeCore.generateMobileConfig(preset: .nextDNS, nextDNSID: "bad!"))
    }

    func testVolumeClampAndTimerFormatting() {
        XCTAssertEqual(FamilyModeCore.clampVolume(0.95, ceiling: 0.7), 0.7, accuracy: 0.001)
        XCTAssertEqual(FamilyModeCore.clampVolume(0.45, ceiling: 0.7), 0.45, accuracy: 0.001)
        XCTAssertEqual(FamilyModeCore.clampVolume(-0.2, ceiling: 0.7), 0.0, accuracy: 0.001)
        XCTAssertEqual(FamilyModeCore.formatRemaining(125), "02:05")
        XCTAssertEqual(FamilyModeCore.formatRemaining(3661), "1:01:01")
        XCTAssertEqual(FamilyModeCore.warningMilestone(previousSeconds: 301, currentSeconds: 300), "5 minutes left in this session.")
        XCTAssertEqual(FamilyModeCore.warningMilestone(previousSeconds: 61, currentSeconds: 60), "1 minute left. Save your work.")
        XCTAssertNil(FamilyModeCore.warningMilestone(previousSeconds: 200, currentSeconds: 199))
    }
}
