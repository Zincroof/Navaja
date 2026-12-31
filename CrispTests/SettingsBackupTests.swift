import XCTest

final class SettingsBackupTests: XCTestCase {
    private typealias Core = SettingsBackupCore

    func testOnlySettingsAreSaved() throws {
        let all: [String: Any] = [
            "crisp.menuWidth": 320, "navaja.quitGuard.quit": true, "crisp.dayNight": Data("x".utf8),
            "crisp.brightness.uuid.A": 40.0, "crisp.boostRestoring": true, "navaja.family.pinHash": "secret",
            "navaja.superKey.capsLockChanged": true, "crisp.acceptedNotice.sound": true, "NSWindow Frame Main": "0 0"
        ]
        let backup = try Core.read(Core.data(settings: all, presets: Data("[]".utf8)))
        XCTAssertEqual(Set(backup.settings.keys), ["crisp.menuWidth", "navaja.quitGuard.quit", "crisp.dayNight"])
        XCTAssertEqual(backup.presets, Data("[]".utf8))
        XCTAssertTrue(Core.isSetting("crisp.brightnessKeySelectedDisplays"))
        XCTAssertFalse(Core.isSetting("navaja.screenshotShare.config"), "a file must not redirect uploads")
    }

    func testOtherFilesAreRefused() throws {
        func problem(_ data: Data) -> Core.Problem? {
            do { _ = try Core.read(data); return nil } catch { return error as? Core.Problem }
        }
        XCTAssertEqual(problem(Data("hello".utf8)), .notSettings)
        let other = try PropertyListSerialization.data(fromPropertyList: ["crisp.menuWidth": 1], format: .xml, options: 0)
        XCTAssertEqual(problem(other), .notSettings)
        let newer: [String: Any] = ["format": Core.format, "version": Core.version + 1, "settings": [String: Any]()]
        XCTAssertEqual(problem(try PropertyListSerialization.data(fromPropertyList: newer, format: .xml, options: 0)), .tooNew)
    }

    func testAFileCannotBringInAnythingElse() throws {
        let file: [String: Any] = ["format": Core.format, "version": 1,
                                   "settings": ["navaja.family.pinHash": "x", "crisp.acceptedNotice.sound": true, "AppleLanguages": ["fr"], "crisp.notch": true]]
        let backup = try Core.read(PropertyListSerialization.data(fromPropertyList: file, format: .xml, options: 0))
        XCTAssertEqual(Array(backup.settings.keys), ["crisp.notch"])
    }

    func testAFileCannotMoveFilesWithoutAsking() throws {
        var plan = CleaningPlan(); plan.isOn = true; plan.asksFirst = false; plan.days = 60
        let backup = try Core.read(Core.data(settings: [CleaningPlan.key: try JSONEncoder().encode(plan)], presets: nil))
        let loaded = try JSONDecoder().decode(CleaningPlan.self, from: XCTUnwrap(backup.settings[CleaningPlan.key] as? Data))
        XCTAssertTrue(loaded.asksFirst && loaded.isOn)
        XCTAssertEqual(loaded.days, 60)
        XCTAssertNil(try Core.read(Core.data(settings: [CleaningPlan.key: "x"], presets: nil)).settings[CleaningPlan.key])
    }

    func testExtraBrightnessAndVolumeCanBeLeftOut() throws {
        let loud = Data(#"{"a":{"level":2,"isMuted":false},"b":{"level":0.5}}"#.utf8), fine = Data(#"{"a":{"boost":1}}"#.utf8)
        let settings: [String: Any] = ["crisp.BoostEnabled.A": true, "crisp.sound.apps": loud, "crisp.sound.outputs": fine, "crisp.notch": true]
        XCTAssertTrue(Core.usesExtraBrightness(settings))
        XCTAssertFalse(Core.usesExtraBrightness(Core.withoutExtraBrightness(settings)))
        XCTAssertTrue(Core.usesExtraVolume(settings))
        let quiet = Core.withoutExtraVolume(settings)
        XCTAssertFalse(Core.usesExtraVolume(quiet))
        XCTAssertEqual(quiet["crisp.sound.outputs"] as? Data, fine)
        let apps = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(quiet["crisp.sound.apps"] as? Data)) as? [String: [String: Any]])
        XCTAssertEqual(apps["a"]?["level"] as? Double, 1)
        XCTAssertEqual(apps["a"]?["isMuted"] as? Bool, false)
        XCTAssertEqual(apps["b"]?["level"] as? Double, 0.5)
        XCTAssertTrue(Core.usesExtraVolume(["crisp.sound.keysRaise": true]))
    }

    func testLoadingAndGoingBack() throws {
        let domain = "test.navaja.backup", defaults = UserDefaults.standard
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: folder)
        }
        let presets = folder.appendingPathComponent("presets.json"), waiting = SettingsLoader.waiting(in: folder)
        func value(_ key: String) -> Any? { defaults.persistentDomain(forName: domain)?[key] }
        defaults.setPersistentDomain(["crisp.menuWidth": 300, "crisp.notch": true, "navaja.family.pinHash": "p"], forName: domain)
        try Data("old".utf8).write(to: presets)

        SettingsLoader.apply(to: domain, in: folder)  // nothing waits
        XCTAssertEqual(value("crisp.menuWidth") as? Int, 300)

        try Core.data(settings: ["crisp.menuWidth": 400], presets: Data("new".utf8)).write(to: waiting)
        SettingsLoader.apply(to: domain, in: folder)
        XCTAssertEqual(value("crisp.menuWidth") as? Int, 400)
        XCTAssertNil(value("crisp.notch"))
        XCTAssertEqual(value("navaja.family.pinHash") as? String, "p")
        XCTAssertEqual(try Data(contentsOf: presets), Data("new".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: waiting.path))

        try FileManager.default.copyItem(at: SettingsLoader.previous(in: folder), to: waiting)
        SettingsLoader.apply(to: domain, in: folder)
        XCTAssertEqual(value("crisp.menuWidth") as? Int, 300)
        XCTAssertEqual(value("crisp.notch") as? Bool, true)
        XCTAssertEqual(try Data(contentsOf: presets), Data("old".utf8))

        try Data("broken".utf8).write(to: waiting)
        SettingsLoader.apply(to: domain, in: folder)
        XCTAssertEqual(value("crisp.menuWidth") as? Int, 300)
        XCTAssertFalse(FileManager.default.fileExists(atPath: waiting.path))
    }
}
