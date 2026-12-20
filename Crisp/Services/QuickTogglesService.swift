import Foundation

/// On-demand macOS quick toggles that run only when clicked and need zero extra permissions.
/// Subprocess work runs off the main actor so the UI never freezes.
@MainActor
final class QuickTogglesService: ObservableObject {
    static let shared = QuickTogglesService()

    @Published private(set) var desktopIconsVisible: Bool = true
    @Published private(set) var hiddenFilesVisible: Bool = false

    private init() {
        refresh()
    }

    func refresh() {
        desktopIconsVisible = readFinderBool("CreateDesktop", defaultValue: true)
        hiddenFilesVisible = readFinderBool("AppleShowAllFiles", defaultValue: false)
    }

    func setDesktopIcons(visible: Bool) {
        setFinderBool("CreateDesktop", value: visible) { [weak self] ok in
            if ok { self?.desktopIconsVisible = visible }
        }
    }

    func setHiddenFiles(visible: Bool) {
        setFinderBool("AppleShowAllFiles", value: visible) { [weak self] ok in
            if ok { self?.hiddenFilesVisible = visible }
        }
    }

    func sleepDisplay() {
        Task.detached(priority: .userInitiated) {
            Self.run("/usr/bin/pmset", ["displaysleepnow"])
        }
    }

    private func setFinderBool(_ key: String, value: Bool, completion: @escaping @MainActor (Bool) -> Void) {
        Task.detached(priority: .userInitiated) {
            let ok = Self.run("/usr/bin/defaults", ["write", "com.apple.finder", key, "-bool", value ? "true" : "false"])
            if ok {
                Self.run("/usr/bin/killall", ["Finder"])
            }
            await MainActor.run { completion(ok) }
        }
    }

    private func readFinderBool(_ key: String, defaultValue: Bool) -> Bool {
        let defaults = UserDefaults(suiteName: "com.apple.finder")
        guard let value = defaults?.object(forKey: key) else { return defaultValue }
        if let boolVal = value as? Bool { return boolVal }
        if let strVal = value as? String {
            return strVal.lowercased() == "true" || strVal == "1" || strVal.lowercased() == "yes"
        }
        return defaultValue
    }

    @discardableResult
    nonisolated private static func run(_ executable: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
