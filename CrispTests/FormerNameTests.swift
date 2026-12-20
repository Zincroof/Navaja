import XCTest

final class FormerNameTests: XCTestCase {
    func testSettingsAndFilesComeAlongOnce() throws {
        let old = "test.former.\(UUID().uuidString)", new = "test.navaja.\(UUID().uuidString)"
        let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = support.appendingPathComponent("Crisp")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: source.appendingPathComponent("presets.json"))
        defer {
            UserDefaults.standard.removePersistentDomain(forName: old)
            UserDefaults.standard.removePersistentDomain(forName: new)
            try? FileManager.default.removeItem(at: support)
        }
        UserDefaults.standard.setPersistentDomain(["a": 1, "b": 1], forName: old)
        UserDefaults.standard.setPersistentDomain(["b": 2], forName: new)
        FormerName.carryOver(from: old, to: new, in: support)
        var result = UserDefaults.standard.persistentDomain(forName: new) ?? [:]
        XCTAssertEqual(result["a"] as? Int, 1)
        XCTAssertEqual(result["b"] as? Int, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: support.appendingPathComponent("Navaja/presets.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.appendingPathComponent("presets.json").path))

        // A setting the user removed afterwards must not return.
        result["a"] = nil
        UserDefaults.standard.setPersistentDomain(result, forName: new)
        FormerName.carryOver(from: old, to: new, in: support)
        XCTAssertNil(UserDefaults.standard.persistentDomain(forName: new)?["a"])
    }
}
