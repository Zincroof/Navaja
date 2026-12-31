import Foundation

extension URLSession {
    /// Keeps replies, cookies and sign-ins in memory only. The shared session writes them to disk.
    static let unsaved = URLSession(configuration: .ephemeral)
}
