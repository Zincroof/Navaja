import Foundation

/// The app was called All In One Display before it was Navaja. Its settings are copied once, and
/// the old ones stay where they are.
enum FormerName {
    static let bundleID = "com.allinonedisplay.app"
    private static let doneKey = "navaja.carriedOver"

    static func carryOver() {
        guard let id = Bundle.main.bundleIdentifier, id != bundleID else { return }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        carryOver(from: bundleID, to: id, in: support)
    }

    static func carryOver(from old: String, to new: String, in support: URL) {
        let defaults = UserDefaults.standard
        let current = defaults.persistentDomain(forName: new) ?? [:]
        guard current[doneKey] == nil else { return }
        let former = defaults.persistentDomain(forName: old)
        var merged = (former ?? [:]).merging(current) { _, kept in kept }
        merged[doneKey] = true
        defaults.setPersistentDomain(merged, forName: new)
        // Only with its settings: the folder's old name is also that of the app this one is built on.
        guard former != nil else { return }
        let source = support.appendingPathComponent("Crisp"), target = support.appendingPathComponent("Navaja")
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        try? FileManager.default.copyItem(at: source, to: target)
    }
}
