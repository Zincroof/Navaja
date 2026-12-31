import AppKit
import AuthenticationServices
import Foundation
import Security

/// Strictly opt-in Spotify & YouTube OAuth 2.0 PKCE integration for the Notch Music page.
/// Nothing is read or sent unless the user turns the option on, agrees to go online and signs in.
@MainActor
final class NotchStreamingService: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = NotchStreamingService()

    private enum Keychain {
        static let service = "ca.navaja.notchstreaming"
        static let spotifyClientID = "spotify.clientID"
        static let spotifyAccess = "spotify.access"
        static let spotifyRefresh = "spotify.refresh"
        static let youtubeClientID = "youtube.clientID"
        static let youtubeAccess = "youtube.access"
        static let youtubeRefresh = "youtube.refresh"
    }

    // Spotify state
    @Published var spotifyClientID: String = ""
    @Published private(set) var isSpotifySignedIn = false
    @Published private(set) var spotifyCurrent: SpotifyTrack?
    @Published private(set) var spotifyIsLiked = false
    @Published private(set) var spotifyQueue: [SpotifyTrack] = []
    @Published private(set) var spotifyPlaylists: [SpotifyPlaylist] = []
    @Published private(set) var spotifySearchResults: [SpotifyTrack] = []
    @Published private(set) var spotifyStatus: String?

    // YouTube state
    @Published var youtubeClientID: String = ""
    @Published private(set) var isYouTubeSignedIn = false
    @Published private(set) var youtubeSubscriptions: [YouTubeItem] = []
    @Published private(set) var youtubePlaylists: [YouTubeItem] = []
    @Published private(set) var youtubeSearchResults: [YouTubeItem] = []
    @Published private(set) var youtubeStatus: String?

    private var authSession: ASWebAuthenticationSession?
    private var authWaiting: OnceContinuation<URL?>?
    private var spotifyAttempt = 0
    private var youtubeAttempt = 0
    private var spotifyGeneration = 0
    private var youtubeGeneration = 0
    private var spotifyRefreshing: Task<Bool, Never>?
    private var youtubeRefreshing: Task<Bool, Never>?
    private var loadedSpotify = false
    private var loadedYouTube = false

    private var spotifyBusy: String { String(localized: "Spotify is busy. Try again in a minute.") }

    private override init() {
        super.init()
        loadSaved()
    }

    /// Reads the Keychain only for the options that are on.
    func loadSaved() {
        if NotchService.shared.showsSpotify, !loadedSpotify {
            loadedSpotify = true
            spotifyClientID = readKeychain(Keychain.spotifyClientID) ?? ""
            isSpotifySignedIn = readKeychain(Keychain.spotifyAccess) != nil
        }
        if NotchService.shared.showsYouTube, !loadedYouTube {
            loadedYouTube = true
            youtubeClientID = readKeychain(Keychain.youtubeClientID) ?? ""
            isYouTubeSignedIn = readKeychain(Keychain.youtubeAccess) != nil
        }
    }

    private var canUseSpotify: Bool {
        NotchService.shared.showsSpotify && isSpotifySignedIn && OnlineNotice.spotify.isAccepted
    }

    private var canUseYouTube: Bool {
        NotchService.shared.showsYouTube && isYouTubeSignedIn && OnlineNotice.youtube.isAccepted
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
    }

    // MARK: - Spotify OAuth & API

    func signInSpotify() async {
        let clientID = spotifyClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            spotifyStatus = "Enter your Spotify Client ID first."
            return
        }
        guard OnlineNotice.spotify.accept() else { return }
        _ = saveKeychain(clientID, account: Keychain.spotifyClientID)

        guard let verifier = NotchStreamingCore.generatePKCEVerifier() else {
            spotifyStatus = "System random generator failed."
            return
        }
        let challenge = NotchStreamingCore.pkceCodeChallenge(for: verifier)
        let state = UUID().uuidString
        guard let url = NotchStreamingCore.spotifyAuthorizeURL(clientID: clientID, challenge: challenge, state: state) else {
            spotifyStatus = "Could not build Spotify sign-in URL."
            return
        }

        spotifyStatus = "Waiting for Spotify sign-in…"
        spotifyAttempt += 1
        let attempt = spotifyAttempt
        let callback = await startWebAuth(url: url, scheme: NotchStreamingCore.oauthCallbackScheme)
        guard let callback,
              let code = NotchStreamingCore.extractOAuthCode(from: callback, expectedState: state) else {
            // A newer sign-in for the same account owns the status now.
            if attempt == spotifyAttempt { spotifyStatus = "Spotify sign-in cancelled." }
            return
        }

        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = NotchStreamingCore.formURLEncoded([
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", NotchStreamingCore.oauthRedirectURI),
            ("client_id", clientID),
            ("code_verifier", verifier)
        ])

        do {
            let (data, resp) = try await URLSession.unsaved.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let access = json["access_token"] as? String else {
                spotifyStatus = "Spotify token exchange failed."
                return
            }
            guard saveKeychain(access, account: Keychain.spotifyAccess) else {
                spotifyStatus = "Could not save Spotify token to Keychain."
                return
            }
            if let refresh = json["refresh_token"] as? String {
                guard saveKeychain(refresh, account: Keychain.spotifyRefresh) else {
                    deleteKeychain(Keychain.spotifyAccess)
                    spotifyStatus = "Could not save Spotify refresh token to Keychain."
                    return
                }
            }
            isSpotifySignedIn = true
            spotifyStatus = "Connected to Spotify."
            await refreshSpotify()
        } catch {
            spotifyStatus = "Spotify error: \(error.localizedDescription)"
        }
    }

    func signOutSpotify() {
        spotifyGeneration += 1
        spotifyRefreshing = nil
        deleteKeychain(Keychain.spotifyAccess)
        deleteKeychain(Keychain.spotifyRefresh)
        isSpotifySignedIn = false
        spotifyCurrent = nil
        spotifyIsLiked = false
        spotifyQueue = []
        spotifyPlaylists = []
        spotifySearchResults = []
        spotifyStatus = "Signed out."
    }

    func refreshSpotify() async {
        guard canUseSpotify else {
            if NotchService.shared.showsSpotify, isSpotifySignedIn {
                spotifyStatus = String(localized: "Sign out and sign in again to go online.")
            }
            return
        }
        let gen = spotifyGeneration
        let queue = await spotifyRequest(path: "/v1/me/player/queue")
        guard gen == spotifyGeneration else { return }
        if queue.status == 429 {
            spotifyStatus = spotifyBusy
            return
        }
        if let queueData = queue.data {
            if spotifyStatus == spotifyBusy { spotifyStatus = nil }
            let parsed = SpotifyParser.parseQueue(queueData)
            if parsed.current?.id != spotifyCurrent?.id {
                spotifyIsLiked = false
            }
            spotifyCurrent = parsed.current
            spotifyQueue = Array(parsed.queue.prefix(15))
            if let cur = parsed.current,
               let path = NotchStreamingCore.spotifyLibraryPath(uris: [cur.uri], contains: true),
               let likedData = await spotifyRequest(path: path).data,
               gen == spotifyGeneration,
               let arr = try? JSONSerialization.jsonObject(with: likedData) as? [Bool],
               let first = arr.first {
                spotifyIsLiked = first
            }
        }
        let playlists = await spotifyRequest(path: "/v1/me/playlists?limit=15")
        guard gen == spotifyGeneration else { return }
        if playlists.status == 429 { spotifyStatus = spotifyBusy }
        if let data = playlists.data {
            spotifyPlaylists = SpotifyParser.parsePlaylists(data)
        }
    }

    func toggleSpotifyLike() async {
        guard canUseSpotify, let cur = spotifyCurrent,
              let path = NotchStreamingCore.spotifyLibraryPath(uris: [cur.uri]) else { return }
        let gen = spotifyGeneration
        let like = !spotifyIsLiked
        let reply = await spotifyRequest(path: path, method: like ? "PUT" : "DELETE")
        guard gen == spotifyGeneration else { return }
        if reply.data != nil {
            if spotifyCurrent?.id == cur.id { spotifyIsLiked = like }
            spotifyStatus = like ? "Saved to Liked Songs." : "Removed from Liked Songs."
        } else {
            spotifyStatus = reply.status == 429 ? spotifyBusy : String(localized: "Could not update Liked Songs.")
        }
    }

    func playSpotifyURI(_ uri: String) async {
        guard canUseSpotify, let body = NotchStreamingCore.spotifyPlayBody(uri: uri) else { return }
        let gen = spotifyGeneration
        let reply = await spotifyRequest(path: "/v1/me/player/play", method: "PUT", body: body)
        guard gen == spotifyGeneration else { return }
        switch reply.status {
        case 200...299:
            spotifyStatus = "Playing on Spotify."
            try? await Task.sleep(for: .milliseconds(350))
            await refreshSpotify()
        case 403: spotifyStatus = String(localized: "Spotify Premium is needed to play from here.")
        case 429: spotifyStatus = spotifyBusy
        case 404: spotifyStatus = "Open Spotify on this Mac to start playback."
        default: spotifyStatus = String(localized: "Could not reach Spotify.")
        }
    }

    func searchSpotify(_ query: String) async {
        guard canUseSpotify else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            spotifySearchResults = []
            return
        }
        var comps = URLComponents()
        comps.path = "/v1/search"
        comps.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "type", value: "track"),
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let pathWithQuery = comps.string else { return }
        let gen = spotifyGeneration
        let reply = await spotifyRequest(path: pathWithQuery)
        guard gen == spotifyGeneration else { return }
        if reply.status == 429 { spotifyStatus = spotifyBusy }
        if let data = reply.data {
            spotifySearchResults = SpotifyParser.parseSearchTracks(data)
        }
    }

    /// `data` is set only on success. `status` is 0 when nothing came back.
    private func spotifyRequest(path: String, method: String = "GET", body: Data? = nil, allowRefresh: Bool = true) async -> (data: Data?, status: Int) {
        guard canUseSpotify, let token = readKeychain(Keychain.spotifyAccess),
              let url = URL(string: "https://api.spotify.com\(path)") else { return (nil, 0) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 12
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        guard let (data, resp) = try? await URLSession.unsaved.data(for: req),
              let http = resp as? HTTPURLResponse else { return (nil, 0) }
        if http.statusCode == 401 && allowRefresh {
            // Another request may have renewed the token while this one was on its way.
            var renewed = readKeychain(Keychain.spotifyAccess) != token
            if !renewed { renewed = await refreshSpotifyAccessToken() }
            if renewed {
                return await spotifyRequest(path: path, method: method, body: body, allowRefresh: false)
            }
            return (nil, 401)
        }
        return ((200...299).contains(http.statusCode) ? data : nil, http.statusCode)
    }

    private func refreshSpotifyAccessToken() async -> Bool {
        if let spotifyRefreshing { return await spotifyRefreshing.value }
        let gen = spotifyGeneration
        let task = Task { await renewSpotifyToken() }
        spotifyRefreshing = task
        let renewed = await task.value
        if gen == spotifyGeneration { spotifyRefreshing = nil }
        return renewed
    }

    private func renewSpotifyToken() async -> Bool {
        let gen = spotifyGeneration
        guard let refresh = readKeychain(Keychain.spotifyRefresh),
              let clientID = readKeychain(Keychain.spotifyClientID), !clientID.isEmpty else { return false }
        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = NotchStreamingCore.formURLEncoded([
            ("grant_type", "refresh_token"),
            ("refresh_token", refresh),
            ("client_id", clientID)
        ])
        guard let (data, resp) = try? await URLSession.unsaved.data(for: req),
              gen == spotifyGeneration, isSpotifySignedIn,
              let http = resp as? HTTPURLResponse else { return false }
        if http.statusCode == 400 || http.statusCode == 401 {
            signOutSpotify()
            spotifyStatus = String(localized: "Sign in to Spotify again.")
            return false
        }
        guard (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let newAccess = json["access_token"] as? String else { return false }
        guard saveKeychain(newAccess, account: Keychain.spotifyAccess) else { return false }
        if let newRefresh = json["refresh_token"] as? String {
            guard saveKeychain(newRefresh, account: Keychain.spotifyRefresh) else { return false }
        }
        return true
    }

    // MARK: - YouTube OAuth & API

    func signInYouTube() async {
        guard let client = NotchStreamingCore.googleClient(youtubeClientID) else {
            youtubeStatus = String(localized: "That is not a Google Client ID. It ends in .apps.googleusercontent.com.")
            return
        }
        let clientID = client.id
        guard OnlineNotice.youtube.accept() else { return }
        _ = saveKeychain(clientID, account: Keychain.youtubeClientID)

        guard let verifier = NotchStreamingCore.generatePKCEVerifier() else {
            youtubeStatus = "System random generator failed."
            return
        }
        let challenge = NotchStreamingCore.pkceCodeChallenge(for: verifier)
        let state = UUID().uuidString
        guard let url = NotchStreamingCore.youtubeAuthorizeURL(clientID: clientID, challenge: challenge, state: state) else {
            youtubeStatus = "Could not build Google sign-in URL."
            return
        }

        youtubeStatus = "Waiting for Google sign-in…"
        youtubeAttempt += 1
        let attempt = youtubeAttempt
        let callback = await startWebAuth(url: url, scheme: client.scheme)
        guard let callback,
              let code = NotchStreamingCore.extractOAuthCode(from: callback, expectedState: state, expectedScheme: client.scheme) else {
            // A newer sign-in for the same account owns the status now.
            if attempt == youtubeAttempt { youtubeStatus = "Google sign-in cancelled." }
            return
        }

        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = NotchStreamingCore.formURLEncoded([
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", client.redirectURI),
            ("client_id", clientID),
            ("code_verifier", verifier)
        ])

        do {
            let (data, resp) = try await URLSession.unsaved.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let access = json["access_token"] as? String else {
                youtubeStatus = "Google token exchange failed."
                return
            }
            guard saveKeychain(access, account: Keychain.youtubeAccess) else {
                youtubeStatus = "Could not save YouTube token to Keychain."
                return
            }
            if let refresh = json["refresh_token"] as? String {
                guard saveKeychain(refresh, account: Keychain.youtubeRefresh) else {
                    deleteKeychain(Keychain.youtubeAccess)
                    youtubeStatus = "Could not save YouTube refresh token to Keychain."
                    return
                }
            }
            isYouTubeSignedIn = true
            youtubeStatus = "Connected to YouTube."
            await refreshYouTube()
        } catch {
            youtubeStatus = "YouTube error: \(error.localizedDescription)"
        }
    }

    func signOutYouTube() {
        youtubeGeneration += 1
        youtubeRefreshing = nil
        deleteKeychain(Keychain.youtubeAccess)
        deleteKeychain(Keychain.youtubeRefresh)
        isYouTubeSignedIn = false
        youtubeSubscriptions = []
        youtubePlaylists = []
        youtubeSearchResults = []
        youtubeStatus = "Signed out."
    }

    func refreshYouTube() async {
        guard canUseYouTube else {
            if NotchService.shared.showsYouTube, isYouTubeSignedIn {
                youtubeStatus = String(localized: "Sign out and sign in again to go online.")
            }
            return
        }
        let gen = youtubeGeneration
        if let subData = await youtubeRequest(path: "/youtube/v3/subscriptions?part=snippet&mine=true&maxResults=15"),
           gen == youtubeGeneration, isYouTubeSignedIn {
            youtubeSubscriptions = YouTubeParser.parseSubscriptions(subData)
        }
        if let plData = await youtubeRequest(path: "/youtube/v3/playlists?part=snippet&mine=true&maxResults=15"),
           gen == youtubeGeneration, isYouTubeSignedIn {
            youtubePlaylists = YouTubeParser.parsePlaylists(plData)
        }
    }

    func searchYouTube(_ query: String) async {
        guard canUseYouTube else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            youtubeSearchResults = []
            return
        }
        var comps = URLComponents()
        comps.path = "/youtube/v3/search"
        comps.queryItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "maxResults", value: "10"),
            URLQueryItem(name: "q", value: trimmed)
        ]
        guard let pathWithQuery = comps.string else { return }
        if let data = await youtubeRequest(path: pathWithQuery) {
            youtubeSearchResults = YouTubeParser.parseSearchVideos(data)
        }
    }

    private func youtubeRequest(path: String, allowRefresh: Bool = true) async -> Data? {
        guard canUseYouTube, let token = readKeychain(Keychain.youtubeAccess),
              let url = URL(string: "https://www.googleapis.com\(path)") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.unsaved.data(for: req),
              let http = resp as? HTTPURLResponse else { return nil }
        if http.statusCode == 401 && allowRefresh {
            var renewed = readKeychain(Keychain.youtubeAccess) != token
            if !renewed { renewed = await refreshYouTubeAccessToken() }
            if renewed {
                return await youtubeRequest(path: path, allowRefresh: false)
            }
            return nil
        }
        return (200...299).contains(http.statusCode) ? data : nil
    }

    private func refreshYouTubeAccessToken() async -> Bool {
        if let youtubeRefreshing { return await youtubeRefreshing.value }
        let gen = youtubeGeneration
        let task = Task { await renewYouTubeToken() }
        youtubeRefreshing = task
        let renewed = await task.value
        if gen == youtubeGeneration { youtubeRefreshing = nil }
        return renewed
    }

    private func renewYouTubeToken() async -> Bool {
        let gen = youtubeGeneration
        guard let refresh = readKeychain(Keychain.youtubeRefresh),
              let clientID = readKeychain(Keychain.youtubeClientID), !clientID.isEmpty else { return false }
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = NotchStreamingCore.formURLEncoded([
            ("grant_type", "refresh_token"),
            ("refresh_token", refresh),
            ("client_id", clientID)
        ])
        guard let (data, resp) = try? await URLSession.unsaved.data(for: req),
              gen == youtubeGeneration, isYouTubeSignedIn,
              let http = resp as? HTTPURLResponse else { return false }
        if http.statusCode == 400 || http.statusCode == 401 {
            signOutYouTube()
            youtubeStatus = String(localized: "Sign in to YouTube again.")
            return false
        }
        guard (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let newAccess = json["access_token"] as? String else { return false }
        return saveKeychain(newAccess, account: Keychain.youtubeAccess)
    }

    // MARK: - ASWebAuthenticationSession & Keychain

    private func startWebAuth(url: URL, scheme: String) async -> URL? {
        // cancel() may not call the old handler, so end that wait here.
        authSession?.cancel()
        authWaiting?.resume(nil)
        return await withCheckedContinuation { continuation in
            let waiting = OnceContinuation<URL?>(continuation)
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: scheme
            ) { @Sendable [weak self] callbackURL, _ in
                waiting.resume(callbackURL)
                Task { @MainActor in self?.endWebAuth(waiting) }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            authWaiting = waiting
            if !session.start() {
                waiting.resume(nil)
                endWebAuth(waiting)
            }
        }
    }

    private func endWebAuth(_ waiting: OnceContinuation<URL?>) {
        guard authWaiting === waiting else { return }
        authWaiting = nil
        authSession = nil
    }

    private func saveKeychain(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keychain.service,
            kSecAttrAccount as String: account
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attrs as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = baseQuery
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private func readKeychain(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keychain.service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deleteKeychain(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keychain.service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
