import XCTest

final class PodcastTests: XCTestCase {
    func testOPMLParsesNestedCaseInsensitiveAndRejectsBadSchemes() {
        let xml = """
        <opml version="2.0"><body>
          <outline text="News"><outline type="rss" text="A" XMLURL="https://a.example/feed"/>
            <outline type="rss" text="A again" xmlUrl="HTTPS://A.EXAMPLE/FEED"/></outline>
          <outline text="Bad" xmlUrl="file:///etc/passwd"/>
          <outline text="Worse" xmlUrl="javascript:alert(1)"/>
          <outline text="B" xmlUrl=" http://b.example/rss "/>
        </body></opml>
        """
        let entries = PodcastOPML.parse(data: Data(xml.utf8))
        XCTAssertEqual(entries.map(\.feedURL), ["https://a.example/feed", "http://b.example/rss"])
        XCTAssertEqual(entries.first?.title, "A")
    }

    func testOPMLExportRoundTrips() {
        let shows = [PodcastShow(id: "x", title: "Fish & <Chips>", feedURL: "https://x.example/feed?a=1&b=2")]
        let entries = PodcastOPML.parse(data: Data(PodcastOPML.export(shows: shows).utf8))
        XCTAssertEqual(entries, [PodcastOPMLEntry(title: "Fish & <Chips>", feedURL: "https://x.example/feed?a=1&b=2")])
    }

    private let rss = """
    <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
      <title>My Show</title><itunes:author>Ann</itunes:author>
      <itunes:image href="https://img.example/a.jpg"/>
      <image><title>Logo</title><url>https://img.example/logo.png</url></image>
      <item><title>One</title><guid>g1</guid><pubDate>Mon, 02 Jan 2023 10:00:00 +0000</pubDate>
        <itunes:duration>01:02:03</itunes:duration><enclosure url="https://cdn.example/1.mp3" length="1" type="audio/mpeg"/></item>
      <item><title><![CDATA[Two]]></title><guid>g2</guid><itunes:duration>45:10</itunes:duration>
        <enclosure url="file:///secret.mp3" length="1" type="audio/mpeg"/></item>
      <item><title>Three</title><guid>g3</guid><itunes:duration>90</itunes:duration>
        <enclosure url="https://cdn.example/3.m4a"/></item>
    </channel></rss>
    """

    func testRSSParse() throws {
        let feed = try XCTUnwrap(PodcastRSSParser.parse(data: Data(rss.utf8), feedURL: "https://f.example"))
        XCTAssertEqual(feed.title, "My Show")
        XCTAssertEqual(feed.author, "Ann")
        XCTAssertEqual(feed.artworkURL, "https://img.example/a.jpg")
        // The file:// enclosure is dropped.
        XCTAssertEqual(feed.episodes.map(\.id), ["g1", "g3"])
        XCTAssertEqual(feed.episodes[0].duration, 3723)
        XCTAssertNotNil(feed.episodes[0].pubDate)
        XCTAssertEqual(feed.episodes[1].duration, 90)
        XCTAssertNil(PodcastRSSParser.parse(data: Data("not xml".utf8), feedURL: "x"))
    }

    func testDurations() {
        XCTAssertEqual(PodcastRSSParser.parseDuration("1:02:03"), 3723)
        XCTAssertEqual(PodcastRSSParser.parseDuration("45:10"), 2710)
        XCTAssertEqual(PodcastRSSParser.parseDuration("90"), 90)
        XCTAssertEqual(PodcastRSSParser.parseDuration("abc"), 0)
    }

    func testMergeKeepsProgressAndReportsOnlyNewEpisodes() {
        var old = PodcastShow(id: "s", title: "S", feedURL: "s")
        old.episodes = [PodcastEpisode(id: "e1", showID: "s", title: "Old", audioURL: "https://a/1.mp3", pubDate: Date(timeIntervalSince1970: 100), position: 42, isPlayed: true, localFilename: "f.mp3", fileSizeBytes: 9)]
        let parsed = ParsedPodcastFeed(title: "New Title", author: "", artworkURL: nil, episodes: [
            PodcastEpisode(id: "e2", showID: "x", title: "Fresh", audioURL: "https://a/2.mp3", pubDate: Date(timeIntervalSince1970: 200)),
            PodcastEpisode(id: "e1", showID: "x", title: "Old", audioURL: "https://a/1.mp3", pubDate: Date(timeIntervalSince1970: 100)),
        ])
        let result = PodcastEngine.merge(existing: old, parsed: parsed)
        XCTAssertEqual(result.newEpisodes.map(\.id), ["e2"])
        XCTAssertEqual(result.updated.title, "New Title")
        XCTAssertEqual(result.updated.episodes.map(\.id), ["e2", "e1"])
        let kept = result.updated.episodes[1]
        XCTAssertEqual(kept.position, 42)
        XCTAssertTrue(kept.isPlayed)
        XCTAssertEqual(kept.localFilename, "f.mp3")
        XCTAssertEqual(result.updated.episodes[0].showID, "s")
    }

    func testListeningTickAndStreak() {
        var stats = PodcastStats()
        PodcastEngine.recordListeningTick(stats: &stats, showID: "s", realElapsed: 10, playbackRate: 2, dayKey: "2024-03-02")
        PodcastEngine.recordListeningTick(stats: &stats, showID: "s", realElapsed: 0, playbackRate: 2, dayKey: "2024-03-02")
        PodcastEngine.recordListeningTick(stats: &stats, showID: "s", realElapsed: 500, playbackRate: 2, dayKey: "2024-03-01")
        PodcastEngine.recordListeningTick(stats: &stats, showID: "t", realElapsed: 5, playbackRate: 0.75, dayKey: "2024-02-29")
        XCTAssertEqual(stats.totalListenedSeconds, 15)
        XCTAssertEqual(stats.timeSavedBySpeedSeconds, 10)
        XCTAssertEqual(stats.secondsByShow["s"], 10)
        XCTAssertEqual(stats.activeDays, ["2024-02-29", "2024-03-02"])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        stats.activeDays = ["2024-02-29", "2024-03-01", "2024-03-02"]
        let reference = calendar.date(from: DateComponents(year: 2024, month: 3, day: 2, hour: 12))!
        XCTAssertEqual(stats.currentStreak(referenceDate: reference, calendar: calendar), 3)
        let nextDay = calendar.date(from: DateComponents(year: 2024, month: 3, day: 3, hour: 12))!
        XCTAssertEqual(stats.currentStreak(referenceDate: nextDay, calendar: calendar), 3)
        let later = calendar.date(from: DateComponents(year: 2024, month: 3, day: 5, hour: 12))!
        XCTAssertEqual(stats.currentStreak(referenceDate: later, calendar: calendar), 0)
        XCTAssertEqual(PodcastStats.formatDuration(3700), "1h 1m")
    }

    func testEvictionPrefersPlayedThenOldestAndProtectsCurrent() {
        func ep(_ id: String, day: Double, played: Bool, size: Int64) -> PodcastEpisode {
            PodcastEpisode(id: id, showID: "s", title: id, audioURL: "u", pubDate: Date(timeIntervalSince1970: day), isPlayed: played, localFilename: "\(id).mp3", fileSizeBytes: size)
        }
        let all = [ep("old", day: 1, played: false, size: 10), ep("playedNew", day: 9, played: true, size: 10), ep("current", day: 0, played: true, size: 10), ep("mid", day: 5, played: false, size: 10)]
        XCTAssertTrue(PodcastEngine.evictionCandidates(episodes: all, cacheLimitBytes: 40, protectedEpisodeID: nil).isEmpty)
        let out = PodcastEngine.evictionCandidates(episodes: all, cacheLimitBytes: 20, protectedEpisodeID: "current")
        XCTAssertEqual(out.map(\.id), ["playedNew", "old"])
    }

    func testDownloadFilenameIsSafe() {
        let name = PodcastEngine.safeDownloadFilename(episodeID: "../../etc/passwd", audioURL: "https://x/a.M4A?token=1")
        XCTAssertTrue(name.hasSuffix(".m4a"))
        XCTAssertFalse(name.contains("/"))
        XCTAssertTrue(PodcastEngine.safeDownloadFilename(episodeID: "a", audioURL: "https://x/a.exe").hasSuffix(".mp3"))
        XCTAssertNotEqual(
            PodcastEngine.safeDownloadFilename(episodeID: "ep1", audioURL: "https://x/a.mp3", showID: "showA"),
            PodcastEngine.safeDownloadFilename(episodeID: "ep1", audioURL: "https://x/a.mp3", showID: "showB")
        )
        let dir = URL(fileURLWithPath: "/tmp/navaja-podcasts/downloads", isDirectory: true)
        XCTAssertNotNil(PodcastEngine.validatedDownloadURL(filename: name, in: dir))
        XCTAssertNil(PodcastEngine.validatedDownloadURL(filename: "../library.json", in: dir))
        XCTAssertNil(PodcastEngine.validatedDownloadURL(filename: "..", in: dir))
        XCTAssertNil(PodcastEngine.validatedDownloadURL(filename: "a\\b.mp3", in: dir))
        XCTAssertNotNil(PodcastEngine.validHTTPURL("https://example.com/ep.mp3"))
        XCTAssertNil(PodcastEngine.validHTTPURL("file:///etc/passwd"))
        XCTAssertNil(PodcastEngine.validHTTPURL("https://"))
    }

    func testDamagedLibraryIsMovedAside() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("library.json")
        XCTAssertNil(PodcastLibraryFile.load(from: file).damagedCopy)
        XCTAssertFalse(PodcastLibraryFile.load(from: file).isBlocked)
        try Data("{broken".utf8).write(to: file)
        let loaded = PodcastLibraryFile.load(from: file, now: Date(timeIntervalSince1970: 5))
        XCTAssertEqual(loaded.damagedCopy?.lastPathComponent, "library-damaged-5.json")
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(loaded.damagedCopy), encoding: .utf8), "{broken")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(loaded.library.shows.isEmpty)
    }

    func testSecureURL() {
        XCTAssertEqual(PodcastEngine.secureURL("http://a.example:80/f?x=1")?.absoluteString, "https://a.example/f?x=1")
        XCTAssertEqual(PodcastEngine.secureURL("https://a.example/f")?.absoluteString, "https://a.example/f")
        XCTAssertNil(PodcastEngine.secureURL("file:///etc/passwd"))
    }
}
