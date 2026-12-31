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

    /// The newest release in GitHub's list, early versions included: its "latest" leaves those out.
    static func newest(inReleases data: Data) -> (tag: String, page: URL?)? {
        guard let releases = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        var best: (tag: String, page: URL?)?
        for release in releases where release["draft"] as? Bool != true {
            guard let tag = release["tag_name"] as? String, number(fromTag: tag).first?.isNumber == true else { continue }
            if let best, !isNewer(tag: tag, than: best.tag) { continue }
            let page = (release["html_url"] as? String).flatMap(URL.init(string:))
            best = (tag, page?.scheme == "https" && page?.host == "github.com" ? page : nil)
        }
        return best
    }
}
