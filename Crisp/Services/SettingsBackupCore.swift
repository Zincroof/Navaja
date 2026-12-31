import Foundation

/// What goes into a settings file, and what comes out of one. Kept apart from the app so it can be tested.
enum SettingsBackupCore {
    static let format = "navaja-settings", version = 1

    struct Backup {
        var settings: [String: Any]
        /// The saved display presets, as the app stores them.
        var presets: Data?
        var date = Date()
    }

    enum Problem: Error, Equatable { case notSettings, tooNew }

    // MARK: What counts as a setting

    /// How things are right now on this Mac, or what to put back later. Never saved, never replaced.
    private static let state: Set<String> = [
        "crisp.PhysicalDisconnectedUUIDs", "crisp.PhysicalParkedDisconnect", "crisp.PhysicalDisplayToggleService.softReconnectPending",
        "crisp.InputSourcesListed", "crisp.boostRestoring", "crisp.dayNight.applied", "crisp.dayNight.originalWallpapers",
        "crisp.didMigrateLegacyDefaults", "crisp.hiDPIAutoEnableSeen", "crisp.launchAtLogin", "crisp.launchAtLogin.prompted",
        "crisp.logitechMouse.original", "crisp.mouse.originals", "crisp.presetRules.before", "crisp.settingsPage",
        "crisp.advancedSettingsLastTab", "crisp.sound.imported", "crisp.volumeCapableDisplays",
        "navaja.batteryMode.active", "navaja.batteryMode.snapshot", "navaja.bluetoothSleep.isOff", "navaja.carriedOver",
        "navaja.launchAgentWatchdog.baseline", "navaja.meetingMode.snapshot", "navaja.notch.timers", "navaja.powerAlerts.usualWatts",
        "navaja.presetRules.startedBatteryMode", "navaja.screenShareSnapshot", "navaja.superKey.capsLockChanged"
    ]
    private static let statePrefixes = [
        "crisp.brightness.uuid.", "crisp.softBrightness", "crisp.BoostSwitchedHDR.",
        // Each Mac shows its own warnings.
        "crisp.acceptedNotice.",
        // Protected by a PIN, which a file must neither carry nor get around.
        "navaja.family.",
        // Where screenshots are uploaded to: a file from someone else must not change that.
        "navaja.screenshotShare.",
        "navaja.goonMode."
    ]

    static func isSetting(_ key: String) -> Bool {
        (key.hasPrefix("crisp.") || key.hasPrefix("navaja.")) && !state.contains(key) && !statePrefixes.contains { key.hasPrefix($0) }
    }

    // MARK: The file

    static func data(settings: [String: Any], presets: Data?, date: Date = Date()) throws -> Data {
        var file: [String: Any] = ["format": format, "version": version, "date": date, "settings": settings.filter { isSetting($0.key) }]
        file["presets"] = presets
        return try PropertyListSerialization.data(fromPropertyList: file, format: .xml, options: 0)
    }

    static func read(_ data: Data) throws -> Backup {
        guard let file = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              file["format"] as? String == format, let number = file["version"] as? Int,
              let settings = file["settings"] as? [String: Any] else { throw Problem.notSettings }
        guard number <= version else { throw Problem.tooNew }
        return Backup(settings: withCleaningThatAsks(settings.filter { isSetting($0.key) }), presets: file["presets"] as? Data,
                      date: file["date"] as? Date ?? Date())
    }

    /// A file, which anyone can make, never leads to files being moved without asking.
    private static func withCleaningThatAsks(_ settings: [String: Any]) -> [String: Any] {
        var settings = settings
        guard let saved = settings.removeValue(forKey: CleaningPlan.key) else { return settings }
        guard var plan = (saved as? Data).flatMap({ try? JSONDecoder().decode(CleaningPlan.self, from: $0) }) else { return settings }
        plan.asksFirst = true
        settings[CleaningPlan.key] = try? JSONEncoder().encode(plan)
        return settings
    }

    // MARK: Loading

    /// The settings become those of the file. What is not a setting stays as it is on this Mac.
    static func merged(_ current: [String: Any], with settings: [String: Any]) -> [String: Any] {
        current.filter { !isSetting($0.key) }.merging(settings.filter { isSetting($0.key) }) { $1 }
    }

    private static let boost = "crisp.BoostEnabled."
    private static let sounds = ["crisp.sound.apps", "crisp.sound.outputs"], raises = "crisp.sound.keysRaise"

    static func usesExtraBrightness(_ settings: [String: Any]) -> Bool {
        settings.contains { $0.key.hasPrefix(boost) && $0.value as? Bool == true }
    }

    static func withoutExtraBrightness(_ settings: [String: Any]) -> [String: Any] { settings.filter { !$0.key.hasPrefix(boost) } }

    static func usesExtraVolume(_ settings: [String: Any]) -> Bool {
        settings[raises] as? Bool == true || sounds.contains { key in
            guard let data = settings[key] as? Data else { return false }
            return capped(data) != data
        }
    }

    /// Every volume at 100% at most. The rest of the sound settings stay.
    static func withoutExtraVolume(_ settings: [String: Any]) -> [String: Any] {
        var settings = settings
        settings[raises] = nil
        for key in sounds { settings[key] = (settings[key] as? Data).map(capped) }
        return settings
    }

    /// The same data when nothing is above 100%.
    private static func capped(_ data: Data) -> Data {
        guard var all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return data }
        var changed = false
        for (name, value) in all {
            guard var sound = value as? [String: Any] else { continue }
            for key in ["level", "boost"] where (sound[key] as? Double ?? 0) > 1 {
                sound[key] = 1.0
                changed = true
            }
            all[name] = sound
        }
        return changed ? (try? JSONSerialization.data(withJSONObject: all)) ?? data : data
    }
}

/// Settings chosen to load wait in a file until the app starts again: running services would write
/// over them, and first have to put back what they changed.
enum SettingsLoader {
    static func waiting(in folder: URL) -> URL { folder.appendingPathComponent("Settings to Load.plist") }
    static func previous(in folder: URL) -> URL { folder.appendingPathComponent("Settings Before Loading.plist") }

    static var folder: URL { URL.applicationSupportDirectory.appendingPathComponent("Navaja", isDirectory: true) }

    /// Before anything reads the settings.
    static func apply() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        apply(to: id, in: folder)
    }

    static func apply(to domain: String, in folder: URL) {
        let file = waiting(in: folder)
        guard let data = try? Data(contentsOf: file) else { return }
        // Gone first, so settings that crash the app are not loaded again at the next start.
        guard (try? FileManager.default.removeItem(at: file)) != nil, let backup = try? SettingsBackupCore.read(data) else { return }
        let defaults = UserDefaults.standard, presets = folder.appendingPathComponent("presets.json")
        let current = defaults.persistentDomain(forName: domain) ?? [:]
        // Without a way back nothing is changed.
        guard let old = try? SettingsBackupCore.data(settings: current, presets: try? Data(contentsOf: presets)),
              (try? old.write(to: previous(in: folder), options: .atomic)) != nil else { return }
        defaults.setPersistentDomain(SettingsBackupCore.merged(current, with: backup.settings), forName: domain)
        if let new = backup.presets { try? new.write(to: presets, options: .atomic) } else { try? FileManager.default.removeItem(at: presets) }
    }
}
