import XCTest

final class NotchMoreTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Lyrics

    func testTimedLines() throws {
        let lyrics = Lyrics(lines: Lyrics.timed("[ar:Someone]\n[00:10.50] first words\n[00:20.00][01:00.00] again\n[00:15.00]\nno time\n[99:99.00] wrong"))
        XCTAssertEqual(lyrics.lines.map(\.text), ["first words", "", "again", "again"])
        XCTAssertEqual(lyrics.lines.map(\.time), [10.5, 15, 20, 60])
        XCTAssertNil(lyrics.index(at: 5))
        XCTAssertEqual(lyrics.index(at: 10.4), 0)
        XCTAssertEqual(lyrics.index(at: 30), 2)
        XCTAssertEqual(lyrics.index(at: 900), 3)
        XCTAssertLessThanOrEqual(Lyrics.timed(String(repeating: "[00:01.00] a\n", count: 5000)).count, Lyrics.mostLines)
    }

    func testPlainLines() {
        let lyrics = Lyrics(lines: Lyrics.plain("\none\n\n\ntwo\n"))
        XCTAssertEqual(lyrics.lines.map(\.text), ["one", "", "two"])
        XCTAssertFalse(lyrics.isTimed)
        XCTAssertNil(lyrics.index(at: 5))
    }

    func testQuestion() throws {
        let one = try XCTUnwrap(Lyrics.Question(title: "A & B + C (Official Video) [4K]", artist: "Söng/er?x=1", album: "", duration: 200.4))
        XCTAssertEqual(one.title, "A & B + C")
        let url = try XCTUnwrap(one.exact), items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(url.host, "lrclib.net")
        XCTAssertEqual(url.scheme, "https")
        XCTAssertTrue(url.absoluteString.contains("%2B"))
        XCTAssertEqual(items?.count, 3)
        XCTAssertEqual(items?.first { $0.name == "artist_name" }?.value, "Söng/er?x=1")
        let split = try XCTUnwrap(Lyrics.Question(title: "Band - Song (Live at Home)", artist: "", album: "", duration: 100))
        XCTAssertEqual([split.artist, split.title], ["Band", "Song (Live at Home)"])
        XCTAssertNil(Lyrics.Question(title: "Song", artist: "", album: "", duration: 100))
        XCTAssertNil(Lyrics.Question(title: "Song", artist: "Band", album: "", duration: 0))
        XCTAssertNil(Lyrics.Question(title: "Song", artist: "Band", album: "", duration: 9000))
    }

    func testOnlyMusicPlayersAreAutomatic() {
        XCTAssertTrue(Lyrics.isMusicPlayer(id: "com.apple.Music", category: ""))
        XCTAssertTrue(Lyrics.isMusicPlayer(id: "some.player", category: "public.app-category.music"))
        XCTAssertFalse(Lyrics.isMusicPlayer(id: "com.apple.Safari", category: "public.app-category.productivity"))
        XCTAssertFalse(Lyrics.isMusicPlayer(id: "", category: ""))
    }

    func testAnswers() throws {
        func read(_ text: String) throws -> Lyrics? { try Lyrics.read(Data(text.utf8)) }
        XCTAssertEqual(try read(#"{"id":1,"plainLyrics":"a","syncedLyrics":"[00:01.00] a"}"#)?.isTimed, true)
        XCTAssertEqual(try read(#"{"plainLyrics":"a\nb","syncedLyrics":null}"#)?.lines.count, 2)
        XCTAssertEqual(try read(#"{"instrumental":true}"#)?.lines, [])
        XCTAssertNil(try read(#"{"plainLyrics":null}"#))
        XCTAssertThrowsError(try read("<html>"))
        let found = #"[{"duration":300,"syncedLyrics":"[00:01.00] far"},{"duration":201,"plainLyrics":"plain"},{"duration":203,"syncedLyrics":"[00:01.00] near"}]"#
        XCTAssertEqual(try Lyrics.best(Data(found.utf8), seconds: 200)?.lines.first?.text, "near")
        XCTAssertNil(try Lyrics.best(Data("[]".utf8), seconds: 200))
    }

    // MARK: Up next

    func testQueue() {
        func read(_ text: String) -> [NowPlaying.Song]? { NowPlaying.readQueue(Data(text.utf8)) }
        XCTAssertEqual(read(#"{"queue":[["Now","A"],["Next","B"],["",""],["Later",""]]}"#), [.init(title: "Next", artist: "B"), .init(title: "Later", artist: "")])
        XCTAssertEqual(read(#"{"queue":[["Now","A"]]}"#), [])
        XCTAssertNil(read(#"{"title":"Song"}"#))
        XCTAssertNil(read("nonsense"))
    }

    // MARK: Bars

    private func levels(_ frequency: Double, loud: Double = 0.5) -> [Double] {
        let bands = SoundBands(rate: 48_000)
        for block in 0..<40 {
            let samples = (0..<512).flatMap { frame -> [Float] in
                let value = Float(sin(2 * .pi * frequency * Double(block * 512 + frame) / 48_000) * loud)
                return [value, value]
            }
            samples.withUnsafeBufferPointer { bands.take($0.baseAddress!, frames: 512, channels: 2) }
        }
        return bands.levels
    }

    func testBars() {
        for (index, center) in SoundBands.centers.enumerated() {
            let levels = levels(center, loud: 0.1)
            XCTAssertEqual(levels.firstIndex(of: levels.max()!), index, "\(center): \(levels)")
        }
        XCTAssertEqual(levels(440, loud: 0), [0, 0, 0, 0, 0])
        XCTAssertGreaterThan(levels(90, loud: 0.5)[0], levels(90, loud: 0.05)[0])
        XCTAssertTrue(levels(90, loud: 1e30).allSatisfy { (0...1).contains($0) })
        // They fall when the sound stops, and wrong values do no lasting harm.
        let bands = SoundBands(rate: 48_000), bad = [Float](repeating: .nan, count: 1024), quiet = [Float](repeating: 0, count: 1024)
        bad.withUnsafeBufferPointer { bands.take($0.baseAddress!, frames: 512, channels: 2) }
        for _ in 0..<400 { quiet.withUnsafeBufferPointer { bands.take($0.baseAddress!, frames: 512, channels: 2) } }
        XCTAssertTrue(bands.levels.allSatisfy { $0 < 0.01 })
    }

    // MARK: Notifications

    func testNotice() throws {
        let words = [(name: "title", value: "Sam"), (name: "subtitle", value: "Family"), (name: "body", value: "Dinner, at 7? ")]
        let notice = try XCTUnwrap(NotchNotice(words: words, description: "Messages, Sam, Family, Dinner, at 7?", date: now))
        XCTAssertEqual([notice.app, notice.title, notice.text], ["Messages", "Sam", "Family\nDinner, at 7?"])
        let unnamed = try XCTUnwrap(NotchNotice(words: [("", "Title"), ("", "Text")], description: "", date: now))
        XCTAssertEqual([unnamed.app, unnamed.title, unnamed.text], ["", "Title", "Text"])
        XCTAssertEqual(NotchNotice(words: [("body", "Only text")], description: "", date: now)?.title, "Only text")
        XCTAssertNil(NotchNotice(words: [("title", " ")], description: "App", date: now))
        let many = (0..<40).compactMap { NotchNotice(words: [("title", "\($0)")], description: "", date: now) }
        let kept = NotchNotice.add(many, to: [unnamed])
        XCTAssertEqual(kept.count, NotchNotice.most)
        XCTAssertEqual(kept.first?.title, "39")
    }

    // MARK: Watching

    func testWatch() {
        let count = AreaWatch.side * AreaWatch.side, still = [UInt8](repeating: 100, count: count)
        var cursor = still, other = still
        cursor[5] = 250
        for i in 0..<20 { other[i] = 200 }
        var changes = AreaWatch(.changes)
        XCTAssertFalse(changes.look(still, at: now))
        XCTAssertFalse(changes.look(cursor, at: now + 2))
        XCTAssertTrue(changes.look(other, at: now + 4))

        var stops = AreaWatch(.stops)
        for second in 0..<30 { XCTAssertFalse(stops.look(still, at: now + Double(second)), "it never moved") }
        for second in 30..<40 { XCTAssertFalse(stops.look(second % 2 == 0 ? still : other, at: now + Double(second))) }
        XCTAssertFalse(stops.look(other, at: now + 45))
        XCTAssertTrue(stops.look(other, at: now + 50))
        var off = AreaWatch(.off)
        XCTAssertFalse(off.look(still, at: now) || off.look(other, at: now))
    }

    func testNotchIsWideEnough() throws {
        let screen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let notch = try XCTUnwrap(NotchGeometry(screen: screen, leftWidth: 764, rightWidth: 764, topInset: 32, menuBarHeight: 32, standsIn: false))
        XCTAssertEqual(notch.open(bodyHeight: 100).width, NotchGeometry.openWidth)
        let all = notch.open(bodyHeight: 100, pages: NotchPage.allCases.count)
        XCTAssertGreaterThanOrEqual((all.width - notch.notch.width) / 2 - 22, Double(NotchPage.allCases.count) * 29 - 2)
        XCTAssertEqual(all.midX, notch.notch.midX)
        XCTAssertEqual(notch.banner.maxY, screen.maxY)
    }

    func testDismissActionSelection() {
        XCTAssertEqual(NotchNotice.dismissAction(from: ["AXPress", "AXCancel", "Name:Close"]), "AXCancel")
        XCTAssertEqual(NotchNotice.dismissAction(from: ["AXPress", "Name:Reply", "Name:Close"]), "Name:Close")
        XCTAssertEqual(NotchNotice.dismissAction(from: ["Name:Show", "Name:Clear All"]), "Name:Clear All")
        XCTAssertNil(NotchNotice.dismissAction(from: ["AXPress", "Name:Reply", "Name:Open", "Name:Mute"]))
    }
}
