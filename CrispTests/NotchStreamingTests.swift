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

        let youtubeURL = NotchStreamingCore.youtubeAuthorizeURL(clientID: "gid456", challenge: challenge, state: "st2")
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
}
