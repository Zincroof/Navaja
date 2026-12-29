import CryptoKit
import Foundation
import Security

/// Pure OAuth 2.0 PKCE helpers and Spotify / YouTube API response parsers for Notch streaming integrations.
/// Zero network or AppKit dependency so all URL builders, PKCE hashes, and JSON parsers are unit-testable.
enum NotchStreamingCore {
    static let oauthCallbackScheme = "navaja"
    static let oauthRedirectURI = "navaja://oauth-callback"

    // MARK: - OAuth 2.0 PKCE (RFC 7636)

    static func generatePKCEVerifier() -> String? {
        var bytes = Data(count: 48)
        let status = bytes.withUnsafeMutableBytes { buf -> OSStatus in
            guard let base = buf.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, 48, base)
        }
        guard status == errSecSuccess else { return nil }
        return base64URLEncode(bytes)
    }

    static func pkceCodeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncode(Data(digest))
    }

    static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func spotifyAuthorizeURL(clientID: String, challenge: String, state: String) -> URL? {
        let cleanID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else { return nil }
        var comps = URLComponents(string: "https://accounts.spotify.com/authorize")
        comps?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: cleanID),
            URLQueryItem(name: "redirect_uri", value: oauthRedirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: "user-read-playback-state user-modify-playback-state user-library-read user-library-modify playlist-read-private")
        ]
        return comps?.url
    }

    static func youtubeAuthorizeURL(clientID: String, challenge: String, state: String) -> URL? {
        let cleanID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else { return nil }
        var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
        comps?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: cleanID),
            URLQueryItem(name: "redirect_uri", value: oauthRedirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/youtube.readonly")
        ]
        return comps?.url
    }

    /// Validates OAuth state (CSRF protection) and extracts the authorization code from the callback URL.
    static func extractOAuthCode(from callbackURL: URL, expectedState: String) -> String? {
        guard let comps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let items = comps.queryItems else {
            return nil
        }
        let map = Dictionary(items.compactMap { item -> (String, String)? in
            guard let val = item.value else { return nil }
            return (item.name, val)
        }, uniquingKeysWith: { _, last in last })

        guard map["state"] == expectedState,
              let code = map["code"], !code.isEmpty else {
            return nil
        }
        return code
    }

    static func formURLEncoded(_ pairs: [(String, String)]) -> Data {
        var comps = URLComponents()
        comps.queryItems = pairs.map { URLQueryItem(name: $0.0, value: $0.1) }
        return Data((comps.percentEncodedQuery ?? "").utf8)
    }
}

// MARK: - Spotify Models & Parser

struct SpotifyTrack: Identifiable, Equatable, Sendable {
    let id: String
    let uri: String
    let title: String
    let artist: String
}

struct SpotifyPlaylist: Identifiable, Equatable, Sendable {
    let id: String
    let uri: String
    let name: String
    let trackCount: Int
}

enum SpotifyParser {
    static func parseQueue(_ data: Data) -> (current: SpotifyTrack?, queue: [SpotifyTrack]) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (nil, [])
        }
        let current = (root["currently_playing"] as? [String: Any]).flatMap(parseTrack)
        let queueRaw = root["queue"] as? [[String: Any]] ?? []
        let queue = queueRaw.compactMap(parseTrack)
        return (current, queue)
    }

    static func parsePlaylists(_ data: Data) -> [SpotifyPlaylist] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap { item in
            guard let id = item["id"] as? String,
                  let uri = item["uri"] as? String,
                  let name = item["name"] as? String else { return nil }
            let tracks = item["tracks"] as? [String: Any]
            let count = (tracks?["total"] as? Int) ?? 0
            return SpotifyPlaylist(id: id, uri: uri, name: name, trackCount: count)
        }
    }

    static func parseSearchTracks(_ data: Data) -> [SpotifyTrack] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tracks = root["tracks"] as? [String: Any],
              let items = tracks["items"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap(parseTrack)
    }

    private static func parseTrack(_ dict: [String: Any]) -> SpotifyTrack? {
        guard let id = dict["id"] as? String,
              let uri = dict["uri"] as? String,
              let name = dict["name"] as? String else { return nil }
        let artists = (dict["artists"] as? [[String: Any]] ?? [])
            .compactMap { $0["name"] as? String }
            .joined(separator: ", ")
        return SpotifyTrack(id: id, uri: uri, title: name, artist: artists)
    }
}

// MARK: - YouTube Models & Parser

struct YouTubeItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let webURL: URL
}

enum YouTubeParser {
    static func parseSubscriptions(_ data: Data) -> [YouTubeItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap { item in
            guard let snippet = item["snippet"] as? [String: Any],
                  let title = snippet["title"] as? String,
                  let resource = snippet["resourceId"] as? [String: Any],
                  let channelID = resource["channelId"] as? String,
                  let url = URL(string: "https://www.youtube.com/channel/\(channelID)") else { return nil }
            return YouTubeItem(id: channelID, title: title, subtitle: "Channel", webURL: url)
        }
    }

    static func parsePlaylists(_ data: Data) -> [YouTubeItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap { item in
            guard let id = item["id"] as? String,
                  let snippet = item["snippet"] as? [String: Any],
                  let title = snippet["title"] as? String,
                  let url = URL(string: "https://www.youtube.com/playlist?list=\(id)") else { return nil }
            return YouTubeItem(id: id, title: title, subtitle: "Playlist", webURL: url)
        }
    }

    static func parseSearchVideos(_ data: Data) -> [YouTubeItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap { item in
            guard let idObj = item["id"] as? [String: Any],
                  let videoID = idObj["videoId"] as? String,
                  let snippet = item["snippet"] as? [String: Any],
                  let title = snippet["title"] as? String,
                  let url = URL(string: "https://www.youtube.com/watch?v=\(videoID)") else { return nil }
            let channel = (snippet["channelTitle"] as? String) ?? ""
            return YouTubeItem(id: videoID, title: title, subtitle: channel, webURL: url)
        }
    }
}
