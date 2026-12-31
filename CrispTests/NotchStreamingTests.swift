import Foundation
import XCTest

final class NotchStreamingTests: XCTestCase {
    func testPKCEAndOAuthCallbackValidation() throws {
        let verifier = try XCTUnwrap(NotchStreamingCore.generatePKCEVerifier())
        XCTAssertGreaterThanOrEqual(verifier.count, 43)
        let challenge = NotchStreamingCore.pkceCodeChallenge(for: verifier)
        XCTAssertFalse(challenge.contains("+"))
        XCTAssertFalse(challenge.contains("/"))
        XCTAssertFalse(challenge.contains("="))

        let spotifyURL = NotchStreamingCore.spotifyAuthorizeURL(clientID: "cid123", challenge: challenge, state: "st1")
        XCTAssertEqual(spotifyURL?.host, "accounts.spotify.com")

        let youtubeURL = NotchStreamingCore.youtubeAuthorizeURL(clientID: "123-abc456.apps.googleusercontent.com", challenge: challenge, state: "st2")
        XCTAssertEqual(youtubeURL?.host, "accounts.google.com")

        let goodCB = URL(string: "navaja://oauth-callback?code=abc&state=st1")!
        XCTAssertEqual(NotchStreamingCore.extractOAuthCode(from: goodCB, expectedState: "st1"), "abc")
        XCTAssertNil(NotchStreamingCore.extractOAuthCode(from: goodCB, expectedState: "wrong-state"))
    }

    func testSpotifyParsers() {
        let queueJSON = Data(#"""
        {
          "currently_playing": {"id":"t1","uri":"spotify:track:t1","name":"Track One","artists":[{"name":"Artist A"}]},
          "queue": [{"id":"t2","uri":"spotify:track:t2","name":"Track Two","artists":[{"name":"Artist B"},{"name":"Artist C"}]}]
        }
        """#.utf8)
        let q = SpotifyParser.parseQueue(queueJSON)
        XCTAssertEqual(q.current?.title, "Track One")
        XCTAssertEqual(q.queue.count, 1)
        XCTAssertEqual(q.queue[0].artist, "Artist B, Artist C")

        let plJSON = Data(#"{"items":[{"id":"p1","uri":"spotify:playlist:p1","name":"Focus","tracks":{"total":42}}]}"#.utf8)
        let pls = SpotifyParser.parsePlaylists(plJSON)
        XCTAssertEqual(pls.count, 1)
        XCTAssertEqual(pls[0].trackCount, 42)
    }

    func testYouTubeParsers() {
        let subJSON = Data(#"{"items":[{"snippet":{"title":"Fireship","resourceId":{"channelId":"UCsBjURrPoezykLs9EqgamOA"}}}]}"#.utf8)
        let subs = YouTubeParser.parseSubscriptions(subJSON)
        XCTAssertEqual(subs.count, 1)
        XCTAssertEqual(subs[0].webURL.absoluteString, "https://www.youtube.com/channel/UCsBjURrPoezykLs9EqgamOA")

        let searchJSON = Data(#"{"items":[{"id":{"videoId":"dQw4w9WgXcQ"},"snippet":{"title":"Demo Video","channelTitle":"Creator"}}]}"#.utf8)
        let vids = YouTubeParser.parseSearchVideos(searchJSON)
        XCTAssertEqual(vids.count, 1)
        XCTAssertEqual(vids[0].webURL.absoluteString, "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
    }

    func testGoogleClientIDAndRedirect() throws {
        let client = try XCTUnwrap(NotchStreamingCore.googleClient("  123-ABC456.apps.googleusercontent.com\n"))
        XCTAssertEqual(client.scheme, "com.googleusercontent.apps.123-abc456")
        XCTAssertEqual(client.redirectURI, "com.googleusercontent.apps.123-abc456:/oauth2redirect")
        for bad in ["", "gid456", "abc-123.apps.googleusercontent.com", "123-abc.apps.googleusercontent.com.evil.example",
                    "123-a/b.apps.googleusercontent.com", "123-abcXappsXgoogleusercontentXcom"] {
            XCTAssertNil(NotchStreamingCore.googleClient(bad), bad)
        }
        let url = try XCTUnwrap(NotchStreamingCore.youtubeAuthorizeURL(clientID: client.id, challenge: "c", state: "s"))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "redirect_uri" }?.value, client.redirectURI)
        XCTAssertEqual(items.first { $0.name == "scope" }?.value, "https://www.googleapis.com/auth/youtube.readonly")

        let callback = URL(string: "\(client.redirectURI)?code=abc&state=s")!
        XCTAssertEqual(NotchStreamingCore.extractOAuthCode(from: callback, expectedState: "s", expectedScheme: client.scheme), "abc")
        XCTAssertNil(NotchStreamingCore.extractOAuthCode(from: callback, expectedState: "s"))
    }

    func testSpotifyLibraryPathsAndPlayBody() throws {
        XCTAssertEqual(NotchStreamingCore.spotifyLibraryPath(uris: ["spotify:track:a1"]), "/v1/me/library?uris=spotify%3Atrack%3Aa1")
        XCTAssertEqual(NotchStreamingCore.spotifyLibraryPath(uris: ["spotify:track:a1"], contains: true),
                       "/v1/me/library/contains?uris=spotify%3Atrack%3Aa1")
        XCTAssertNil(NotchStreamingCore.spotifyLibraryPath(uris: []))
        XCTAssertNil(NotchStreamingCore.spotifyLibraryPath(uris: Array(repeating: "spotify:track:a", count: 41)))
        for bad in ["spotify:track:", "spotify:artist:a", "spotify:track:a&x=1", "spotify:track:a\n", "https://x"] {
            XCTAssertFalse(NotchStreamingCore.isValidSpotifyURI(bad), bad)
            XCTAssertNil(NotchStreamingCore.spotifyPlayBody(uri: bad), bad)
        }
        func body(_ uri: String) throws -> [String: Any] {
            let data = try XCTUnwrap(NotchStreamingCore.spotifyPlayBody(uri: uri))
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        XCTAssertEqual(try body("spotify:playlist:p1")["context_uri"] as? String, "spotify:playlist:p1")
        XCTAssertEqual(try body("spotify:track:t1")["uris"] as? [String], ["spotify:track:t1"])
    }

    func testPlaylistCount() {
        let json = Data(#"{"items":[null,{"id":"a","uri":"spotify:playlist:a","name":"New","items":{"total":7},"tracks":{"total":1}},{"id":"b","uri":"spotify:playlist:b","name":"Other"}]}"#.utf8)
        XCTAssertEqual(SpotifyParser.parsePlaylists(json).map(\.trackCount), [7, nil])
    }
}
