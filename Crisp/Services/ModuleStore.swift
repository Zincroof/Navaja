import Combine
import Foundation

/// Persists the user's selected Navaja module set (driven by `navaja://configure`
/// or the in-app picker). Off-by-default tools stay dormant when not enabled.
@MainActor
final class ModuleStore: ObservableObject {
    static let shared = ModuleStore()
    static let enabledKey = "navaja.enabledModules"
    static let activeSuiteKey = "navaja.activeSuite"

    @Published private(set) var enabledIDs: Set<String>
    @Published private(set) var activeSuiteID: String?
    @Published private(set) var lastConfigureSummary: String?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let saved = defaults.stringArray(forKey: Self.enabledKey) {
            self.enabledIDs = Set(saved.filter { FeatureCatalog.knownIDs.contains($0) })
        } else {
            self.enabledIDs = FeatureCatalog.defaultEnabledIDs
        }
        let savedSuite = defaults.string(forKey: Self.activeSuiteKey)
        self.activeSuiteID = savedSuite.flatMap { FeatureCatalog.suite(id: $0)?.id }
    }

    func isEnabled(_ id: String) -> Bool {
        enabledIDs.contains(id)
    }

    func setEnabled(_ enabled: Bool, for id: String) {
        guard FeatureCatalog.knownIDs.contains(id) else { return }
        if enabled {
            enabledIDs.insert(id)
        } else {
            enabledIDs.remove(id)
        }
        activeSuiteID = nil
        persist()
    }

    @discardableResult
    func applySuite(_ suiteID: String) -> Bool {
        guard let suite = FeatureCatalog.suite(id: suiteID) else { return false }
        enabledIDs = Set(suite.featureIDs.filter { FeatureCatalog.knownIDs.contains($0) })
        activeSuiteID = suite.id
        lastConfigureSummary = "\(suite.name) is on (\(enabledIDs.count) tools)."
        persist()
        return true
    }

    /// Every finished tool. Their own switches stay as they are.
    func enableAll() {
        enabledIDs = Set(FeatureCatalog.features.filter(\.shipped).map(\.id))
        activeSuiteID = nil
        lastConfigureSummary = nil
        persist()
    }

    func resetToDefaults() {
        enabledIDs = FeatureCatalog.defaultEnabledIDs
        activeSuiteID = nil
        lastConfigureSummary = String(localized: "Reset (\(enabledIDs.count) tools on).")
        persist()
    }

    /// The tools a setup link turns on. Any website can open one, so the user is asked with this first.
    static func toolNames(inConfigureURL url: URL) -> [String]? {
        guard let request = FeatureCatalog.parseConfigureURL(url) else { return nil }
        return Set(request.enabledIDs).compactMap { FeatureCatalog.featuresByID[$0]?.name }.sorted()
    }

    /// Applies a `navaja://configure?enable=...` (or `?suite=...`) link.
    /// Returns a human-readable summary if valid, or `nil` if the URL was unrelated.
    @discardableResult
    func applyConfigureURL(_ url: URL) -> String? {
        guard let request = FeatureCatalog.parseConfigureURL(url) else { return nil }
        let applied = Set(request.enabledIDs)
        guard !applied.isEmpty else {
            let summary = String(localized: "This setup link has no tools Navaja knows.")
            lastConfigureSummary = summary
            return summary
        }

        enabledIDs = applied
        activeSuiteID = request.suiteID
        persist()

        var summary: String
        if let suiteID = request.suiteID, let suite = FeatureCatalog.suite(id: suiteID) {
            summary = String(localized: "\(suite.name) is set up. Tools on: \(applied.count).")
        } else {
            summary = String(localized: "Navaja is set up. Tools on: \(applied.count).")
        }
        if !request.ignoredIDs.isEmpty {
            summary += " " + String(localized: "Unknown tools skipped: \(request.ignoredIDs.count).")
        }
        let comingSoon = applied.compactMap { FeatureCatalog.featuresByID[$0] }.filter { !$0.shipped }.map(\.name)
        if !comingSoon.isEmpty {
            summary += " " + String(localized: "Not ready yet: \(comingSoon.joined(separator: ", ")).")
        }
        lastConfigureSummary = summary
        return summary
    }

    private func persist() {
        defaults.set(Array(enabledIDs).sorted(), forKey: Self.enabledKey)
        if let activeSuiteID {
            defaults.set(activeSuiteID, forKey: Self.activeSuiteKey)
        } else {
            defaults.removeObject(forKey: Self.activeSuiteKey)
        }
    }
}
