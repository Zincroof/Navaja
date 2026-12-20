import Foundation

enum AppInfo {
    /// CFBundleShortVersionString of the running bundle.
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
}
