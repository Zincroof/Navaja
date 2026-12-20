import XCTest

final class NowPlayingTests: XCTestCase {
    private func read(_ text: String) -> (item: NowPlaying?, artwork: NowPlaying.Artwork)? { NowPlaying.read(Data(text.utf8)) }

    func testReadsALine() throws {
        let line = try XCTUnwrap(read(#"{"title":"Song","artist":"Band","duration":200,"elapsedtime":10,"playbackrate":2,"playing":true,"pid":42,"timestamp":1000,"artwork":"AQI="}"#))
        let item = try XCTUnwrap(line.item)
        XCTAssertEqual(item.title, "Song")
        XCTAssertEqual(item.pid, 42)
        XCTAssertEqual(line.artwork, .new(Data([1, 2])))
        XCTAssertEqual(item.elapsed(at: Date(timeIntervalSince1970: 1005)), 20)
        XCTAssertEqual(item.elapsed(at: Date(timeIntervalSince1970: 9000)), 200)
        XCTAssertEqual(item.elapsed(at: Date(timeIntervalSince1970: 0)), 10)
    }

    func testPausedStaysWhereItIs() throws {
        let item = try XCTUnwrap(read(#"{"title":"Song","duration":0,"elapsedtime":10,"playbackrate":0,"playing":false,"timestamp":1000}"#)?.item)
        XCTAssertEqual(item.elapsed(at: Date(timeIntervalSince1970: 5000)), 10)
    }

    func testNothingPlayingAndNonsense() {
        XCTAssertNil(read(#"{"playing":false,"pid":0}"#)?.item)
        XCTAssertEqual(read(#"{"playing":false}"#)?.artwork, .same)
        XCTAssertEqual(read(#"{"title":"A","artwork":""}"#)?.artwork, NowPlaying.Artwork.none)
        XCTAssertTrue(read("perl: warning") == nil)
    }

    func testClock() {
        XCTAssertEqual(NowPlaying.clock(65), "1:05")
        XCTAssertEqual(NowPlaying.clock(3725), "1:02:05")
        XCTAssertEqual(NowPlaying.clock(-4), "0:00")
    }

    func testNotchGeometry() throws {
        let screen = CGRect(x: 100, y: 50, width: 1728, height: 1117)
        let real = try XCTUnwrap(NotchGeometry(screen: screen, leftWidth: 764, rightWidth: 764, topInset: 32, menuBarHeight: 32, standsIn: false))
        XCTAssertEqual(real.notch, CGRect(x: 864, y: 1135, width: 200, height: 32))
        XCTAssertEqual(real.sensor(showsSides: false), real.notch)
        XCTAssertEqual(real.open(bodyHeight: 100).maxY, screen.maxY)
        XCTAssertEqual(real.open(bodyHeight: 100).midX, real.notch.midX)
        XCTAssertNil(NotchGeometry(screen: screen, leftWidth: nil, rightWidth: nil, topInset: 0, menuBarHeight: 24, standsIn: false))
        let other = try XCTUnwrap(NotchGeometry(screen: screen, leftWidth: nil, rightWidth: nil, topInset: 0, menuBarHeight: 24, standsIn: true))
        XCTAssertEqual(other.sensor(showsSides: true).height, 3)
        XCTAssertEqual(other.notch.midX, screen.midX)
    }
}
