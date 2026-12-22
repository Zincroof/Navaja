import AppKit
import UniformTypeIdentifiers

/// Saves all settings to one file and loads them again.
@MainActor
enum SettingsBackupService {
    static var canUndo: Bool { FileManager.default.fileExists(atPath: SettingsLoader.previous(in: SettingsLoader.folder).path) }

    static func save() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.propertyList]
        panel.nameFieldStringValue = "Navaja Settings.plist"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let presets = try? Data(contentsOf: SettingsLoader.folder.appendingPathComponent("presets.json"))
            try SettingsBackupCore.data(settings: UserDefaults.standard.persistentDomain(forName: id) ?? [:], presets: presets)
                .write(to: url, options: .atomic)
            QuickToast.show(String(localized: "Settings saved"), symbol: "checkmark.circle")
        } catch {
            tell(String(localized: "Your Settings Were Not Saved"), error.localizedDescription)
        }
    }

    static func load() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load(url, title: String(localized: "Load These Settings?"))
    }

    static func undo() { load(SettingsLoader.previous(in: SettingsLoader.folder), title: String(localized: "Go Back to Your Earlier Settings?")) }

    private static func load(_ url: URL, title: String) {
        let failed = String(localized: "The Settings Were Not Loaded")
        do {
            var backup = try SettingsBackupCore.read(Data(contentsOf: url))
            let date = backup.date.formatted(date: .long, time: .shortened)
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = String(localized: "Saved on \(date). They replace your settings now, and Navaja opens again. You can undo this.")
            alert.addButton(withTitle: String(localized: "Load"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            // The warnings count for this Mac too. Declined, that part stays off and the rest loads.
            if SettingsBackupCore.usesExtraBrightness(backup.settings), !BoostNotice.brightness.accept() {
                backup.settings = SettingsBackupCore.withoutExtraBrightness(backup.settings)
            }
            if SettingsBackupCore.usesExtraVolume(backup.settings), !BoostNotice.sound.accept() {
                backup.settings = SettingsBackupCore.withoutExtraVolume(backup.settings)
            }
            try FileManager.default.createDirectory(at: SettingsLoader.folder, withIntermediateDirectories: true)
            try SettingsBackupCore.data(settings: backup.settings, presets: backup.presets, date: backup.date)
                .write(to: SettingsLoader.waiting(in: SettingsLoader.folder), options: .atomic)
            try openAgain()
        } catch SettingsBackupCore.Problem.notSettings {
            tell(failed, String(localized: "This is not a Navaja settings file."))
        } catch SettingsBackupCore.Problem.tooNew {
            tell(failed, String(localized: "A newer version of Navaja made this file. Update Navaja first."))
        } catch {
            try? FileManager.default.removeItem(at: SettingsLoader.waiting(in: SettingsLoader.folder))
            tell(failed, error.localizedDescription)
        }
    }

    /// Quits as usual, so everything is put back, and opens the app once it is gone.
    private static func openAgain() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // macOS refuses to open an app in the moment it closes, so it tries a few times.
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.3; done; for i in 1 2 3 4 5; do sleep 1; /usr/bin/open \"$2\" && exit; done",
                             "sh", String(getpid()), Bundle.main.bundlePath]
        try process.run()
        NSApp.terminate(nil)
    }

    private static func tell(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}
