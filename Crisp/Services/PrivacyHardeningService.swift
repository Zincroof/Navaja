import AppKit
import Foundation

/// Safe, reversible, zero-sudo user-space privacy toggles for macOS telemetry & web suggestions,
/// plus one-click deep links to SIP-protected System Settings panes.
/// Never touches system files, never disables SIP, and never breaks macOS updates or the App Store.
@MainActor
final class PrivacyHardeningService: ObservableObject {
    static let shared = PrivacyHardeningService()

    struct ToggleItem: Identifiable, Sendable {
        let id: String
        let title: String
        let detail: String
        let domain: String
        let key: String
        /// Value written when "hardened" (privacy ON).
        let privateValue: String
        /// Value written when reverted to macOS default.
        let defaultValue: String
        /// Type flag passed to `/usr/bin/defaults write`.
        let valueType: String
    }

    static let items: [ToggleItem] = [
        ToggleItem(
            id: "apple-ads",
            title: String(localized: "Turn Off Personalized Apple Ads"),
            detail: String(localized: "For the App Store, News and Stocks"),
            domain: "com.apple.AdLib",
            key: "allowApplePersonalizedAdvertising",
            privateValue: "0",
            defaultValue: "1",
            valueType: "-bool"
        ),
        ToggleItem(
            id: "lookup-suggestions",
            title: String(localized: "Turn Off Look Up Web Suggestions"),
            detail: String(localized: "Look Up stops sending the words you select to Apple"),
            domain: "com.apple.lookup.shared",
            key: "LookupSuggestionsDisabled",
            privateValue: "1",
            defaultValue: "0",
            valueType: "-bool"
        ),
        ToggleItem(
            id: "siri-analytics",
            title: String(localized: "Turn Off Siri Data Sharing"),
            detail: String(localized: "Stops sharing Siri and Dictation recordings with Apple"),
            domain: "com.apple.assistant.support",
            key: "Siri Data Sharing Opt-In Status",
            privateValue: "2",
            defaultValue: "1",
            valueType: "-int"
        ),
        ToggleItem(
            id: "crash-dialog",
            title: String(localized: "Hide Crash Messages"),
            detail: "macOS stops asking to send a report when an app crashes",
            domain: "com.apple.CrashReporter",
            key: "DialogType",
            privateValue: "none",
            defaultValue: "crashreport",
            valueType: "-string"
        )
    ]

    struct SettingsLink: Identifiable, Sendable {
        let id: String
        let title: String
        let urlString: String
    }

    static let settingsLinks: [SettingsLink] = [
        SettingsLink(
            id: "analytics",
            title: String(localized: "Analytics & Improvements…"),
            urlString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Analytics"
        ),
        SettingsLink(
            id: "advertising",
            title: String(localized: "Apple Advertising…"),
            urlString: "x-apple.systempreferences:com.apple.preference.security?Privacy_Advertising"
        ),
        SettingsLink(
            id: "siri",
            title: String(localized: "Siri & Dictation…"),
            urlString: "x-apple.systempreferences:com.apple.Siri-Settings.extension"
        )
    ]

    @Published private(set) var hardenedStates: [String: Bool] = [:]
    @Published private(set) var busyItemID: String?
    @Published private(set) var statusMessage: String?

    private init() {}

    func refreshAll() {
        let items = Self.items
        Task.detached(priority: .utility) {
            var states: [String: Bool] = [:]
            for item in items {
                states[item.id] = Self.readIsHardened(item)
            }
            let snapshot = states
            await MainActor.run {
                self.hardenedStates = snapshot
            }
        }
    }

    func setHardened(_ hardened: Bool, for item: ToggleItem) {
        guard busyItemID == nil else { return }
        busyItemID = item.id

        Task.detached(priority: .userInitiated) {
            let ok: Bool
            if hardened {
                ok = Self.writeDefault(domain: item.domain, key: item.key, type: item.valueType, value: item.privateValue)
            } else {
                let res = Self.runDefaults(["delete", item.domain, item.key])
                // defaults delete exits 1 if the key was already absent; verify actual state.
                ok = (res.status == 0) || !Self.readIsHardened(item)
            }
            let actual = Self.readIsHardened(item)
            await MainActor.run {
                self.busyItemID = nil
                self.hardenedStates[item.id] = actual
                self.statusMessage = ok
                    ? "\(item.title): \(hardened ? "enabled" : "reverted to system default")."
                    : "\(item.title) failed. Nothing was changed."
            }
        }
    }

    func openSettingsLink(_ link: SettingsLink) {
        guard let url = URL(string: link.urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    private nonisolated static func readIsHardened(_ item: ToggleItem) -> Bool {
        let out = runDefaults(["read", item.domain, item.key]).stdout
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if item.valueType == "-bool" {
            return out == "1" ? item.privateValue == "1" : (out == "0" ? item.privateValue == "0" : false)
        }
        return out == item.privateValue
    }

    private nonisolated static func writeDefault(domain: String, key: String, type: String, value: String) -> Bool {
        let writeValue: String
        if type == "-bool" {
            writeValue = value == "1" ? "true" : "false"
        } else {
            writeValue = value
        }
        return runDefaults(["write", domain, key, type, writeValue]).status == 0
    }

    private nonisolated static func runDefaults(_ arguments: [String]) -> (status: Int32, stdout: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let text = String(data: data, encoding: .utf8) ?? ""
            return (process.terminationStatus, text)
        } catch {
            return (-1, "")
        }
    }
}
