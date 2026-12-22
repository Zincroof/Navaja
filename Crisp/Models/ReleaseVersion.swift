import Foundation

/// Compares a GitHub release tag with the running version.
enum ReleaseVersion {
    /// "v0.2.0-beta.1" becomes "0.2.0". The app itself only knows the plain number.
    static func number(fromTag tag: String) -> String {
        let plain = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return String(plain.prefix { $0 != "-" && $0 != "+" })
    }

    static func isNewer(tag: String, than current: String) -> Bool {
        number(fromTag: tag).compare(number(fromTag: current), options: .numeric) == .orderedDescending
    }
}
