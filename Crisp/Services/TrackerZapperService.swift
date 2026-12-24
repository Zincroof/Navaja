import AppKit
import Foundation

/// Offline URL tracking-parameter cleaner (Tracker Zapper-inspired).
/// Zero background polling, zero network calls, zero permissions.
@MainActor
final class TrackerZapperService: ObservableObject {
    static let shared = TrackerZapperService()

    nonisolated static let exactTrackingKeys: Set<String> = [
        "fbclid", "gclid", "gbraid", "wbraid", "msclkid", "dclid", "twclid", "yclid",
        "mc_cid", "mc_eid", "igshid", "igsh", "si", "ref", "ref_src", "ref_url",
        "spm", "vero_id", "vero_conv", "hsctatracking", "_hsenc", "_hsmi",
        "mkt_tok", "oly_enc_id", "oly_anon_id", "rb_clickid", "s_kwcid", "icid"
    ]

    nonisolated static let trackingPrefixes: [String] = [
        "utm_", "pk_", "mtm_", "sc_"
    ]

    @Published private(set) var lastStatus: String?
    @Published private(set) var lastRemovedCount: Int = 0

    private init() {}

    /// Strips known tracking query parameters from a URL string.
    /// Returns nil if the input is not a valid http/https URL.
    nonisolated static func cleanURL(_ raw: String) -> (cleaned: String, removedCount: Int)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.host != nil else {
            return nil
        }

        guard let queryItems = components.queryItems, !queryItems.isEmpty else {
            return (trimmed, 0)
        }

        let filtered = queryItems.filter { !isTrackingParameter($0.name) }
        let removed = queryItems.count - filtered.count
        guard removed > 0 else {
            return (trimmed, 0)
        }

        components.queryItems = filtered.isEmpty ? nil : filtered
        return (components.string ?? trimmed, removed)
    }

    nonisolated static func isTrackingParameter(_ name: String) -> Bool {
        let lower = name.lowercased()
        if exactTrackingKeys.contains(lower) { return true }
        return trackingPrefixes.contains { lower.hasPrefix($0) }
    }

    func cleanClipboard() {
        let pasteboard = NSPasteboard.general
        guard let current = pasteboard.string(forType: .string) else {
            lastRemovedCount = 0
            lastStatus = String(localized: "There is no text on the clipboard.")
            return
        }

        guard let result = Self.cleanURL(current) else {
            lastRemovedCount = 0
            lastStatus = String(localized: "There is no link on the clipboard.")
            return
        }

        lastRemovedCount = result.removedCount
        if result.removedCount == 0 {
            lastStatus = String(localized: "This link has no tracking codes.")
            return
        }

        pasteboard.clearContents()
        pasteboard.setString(result.cleaned, forType: .string)
        lastStatus = (result.removedCount == 1 ? String(localized: "Removed 1 tracking code.") : String(localized: "Removed \(result.removedCount) tracking codes."))
    }
}
