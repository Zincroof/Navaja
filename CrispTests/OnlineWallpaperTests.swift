import XCTest

final class OnlineWallpaperTests: XCTestCase {
    func testNASA() throws {
        func item(_ id: String, _ links: String) -> String { #"{"data":[{"nasa_id":"\#(id)","title":"The &amp; Nebula","center":"JPL","secondary_creator":"NASA/JPL"}],"links":[\#(links)]}"# }
        func link(_ name: String, _ width: Int, _ height: Int, _ size: Int = 1000) -> String { #"{"href":"http://images-assets.nasa.gov/image/A B/\#(name)","width":\#(width),"height":\#(height),"size":\#(size)}"# }
        let small = link("a~small.jpg", 640, 360)
        let items = [item("good", [link("a~orig.tif", 6000, 3000), link("a~large.jpg", 6000, 3000), small].joined(separator: ",")),
                     item("low", [link("b~orig.jpg", 3840, 2159), small].joined(separator: ",")), item("tall", [link("c~orig.jpg", 4000, 5000), small].joined(separator: ",")),
                     item("huge", [link("d~orig.jpg", 9000, 5000, 200_000_000), small].joined(separator: ",")), item("elsewhere", #"{"href":"https://example.com/a.jpg","width":5000,"height":3000}"# + "," + small)]
        let answer = try OnlineWallpaper.read(Data(#"{"collection":{"items":[\#(items.joined(separator: ","))],"links":[{"rel":"next","href":"http://images-api.nasa.gov/search?q=a&page=2"}]}}"#.utf8), from: .nasa)
        XCTAssertEqual(answer.next, "2")
        XCTAssertEqual(answer.found.map(\.id), ["good"])
        let one = try XCTUnwrap(answer.found.first)
        XCTAssertEqual(one.file.absoluteString, "https://images-assets.nasa.gov/image/A%20B/a~large.jpg")
        XCTAssertEqual(one.preview.lastPathComponent, "a~small.jpg")
        XCTAssertEqual(one.title, "The & Nebula")
        XCTAssertEqual(one.credit, "NASA/JPL")
        XCTAssertEqual(one.fileName, "The Nebula good.jpg")
        XCTAssertTrue(OnlineWallpaper.isWide(one.size))
    }

    func testCommons() throws {
        func page(_ title: String, _ index: Int, _ width: Int, _ height: Int) -> String {
            #"{"title":"File:\#(title)","index":\#(index),"imageinfo":[{"size":5000000,"width":\#(width),"height":\#(height),"thumburl":"https://thumb.wikimedia.org/a/500px-x.jpg?utm_source=y","url":"https://upload.wikimedia.org/a/x.jpg?utm_source=y","descriptionurl":"https://commons.wikimedia.org/wiki/File:x.jpg","extmetadata":{"Artist":{"value":"<a href=\"//x\">H. Zell</a>"},"LicenseShortName":{"value":"CC BY-SA 3.0"},"Other":{"value":3}}}]}"#
        }
        let json = #"{"continue":{"gsroffset":50},"query":{"pages":[\#(page("Second: sea.jpg", 2, 4000, 3000)),\#(page("First.JPG", 1, 5000, 3000)),\#(page("Low.jpg", 3, 3000, 2000)),{"title":"File:None.jpg"}]}}"#
        let answer = try OnlineWallpaper.read(Data(json.utf8), from: .commons)
        XCTAssertEqual(answer.next, "50")
        XCTAssertEqual(answer.found.map(\.title), ["First", "Second: sea"])
        XCTAssertEqual(answer.found[0].credit, "H. Zell, CC BY-SA 3.0")
        XCTAssertEqual(answer.found[0].file.absoluteString, "https://upload.wikimedia.org/a/x.jpg")
        XCTAssertEqual(answer.found[1].fileName, "Second sea.jpg")
        XCTAssertEqual(try OnlineWallpaper.read(Data(#"{"batchcomplete":true}"#.utf8), from: .commons).found, [])
    }

    func testProblems() {
        for (text, isBusy) in [(#"{"error":{"code":"cirrussearch-too-busy-error"}}"#, true), (#"{"error":{"code":"badvalue"}}"#, false), ("You are making too many requests", false)] {
            XCTAssertThrowsError(try OnlineWallpaper.read(Data(text.utf8), from: .commons)) { error in
                if case OnlineWallpaper.Problem.busy = error { XCTAssertTrue(isBusy, text) } else { XCTAssertFalse(isBusy, text) }
            }
        }
    }

    func testAddresses() throws {
        let nasa = try XCTUnwrap(OnlineWallpaper.address(.nasa, search: "moon & earth+sun", after: "2", isWide: false)).absoluteString
        XCTAssertTrue(nasa.contains("q=moon%20%26%20earth%2Bsun&"), nasa)
        XCTAssertTrue(nasa.hasSuffix("page=2"), nasa)
        let commons = try XCTUnwrap(OnlineWallpaper.address(.commons, search: "sea filew:<10 \"x\"", after: "100", isWide: true))
        let items = URLComponents(url: commons, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.first { $0.name == "gsroffset" }?.value, "100")
        XCTAssertEqual(items?.first { $0.name == "gsrsearch" }?.value, "sea filew 10 x incategory:\"Featured pictures on Wikimedia Commons\" filemime:jpeg filew:>7679 fileh:2160,3840")
        let topic = try XCTUnwrap(OnlineWallpaper.address(.commons, search: "cities", after: "a|b", isWide: false)), parts = URLComponents(url: topic, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(parts?.first { $0.name == "gcmtitle" }?.value, "Category:Featured pictures of cityscapes")
        XCTAssertEqual(parts?.first { $0.name == "gcmcontinue" }?.value, "a|b")
        XCTAssertNil(parts?.first { $0.name == "gsrsearch" })
        for no in ["http://commons.wikimedia.org/a", "https://commons.wikimedia.org.example.com/a", "https://example.com", "file:///a"] { XCTAssertFalse(OnlineWallpaper.isAllowed(try XCTUnwrap(URL(string: no))), no) }
        XCTAssertTrue(OnlineWallpaper.isAllowed(commons))
    }

    func testNames() throws {
        let url = try XCTUnwrap(URL(string: "https://upload.wikimedia.org/a/x.jpg"))
        let bad = OnlineWallpaper(id: "File:x", title: "../../.ssh/keys:\n" + String(repeating: "é", count: 300), credit: "", page: url, preview: url, file: url, size: .zero, bytes: nil)
        XCTAssertTrue(bad.fileName.hasPrefix("ssh keys é"), bad.fileName)
        XCTAssertLessThan(bad.fileName.utf8.count, 255)
        XCTAssertFalse(bad.fileName.contains("/"))
        XCTAssertEqual(OnlineWallpaper.plain("<b>A</b>\n &quot;B&quot; &amp;lt;"), "A \"B\" &lt;")
    }

    func testSplitting() {
        // A small one on the right, lower edges level.
        let left = CGRect(x: 0, y: 0, width: 2000, height: 1000), right = CGRect(x: 2000, y: 0, width: 1000, height: 500)
        XCTAssertEqual(Wallpaper.parts(of: CGSize(width: 6000, height: 4000), over: [left, right]),
                       [CGRect(x: 0, y: 1000, width: 4000, height: 2000), CGRect(x: 4000, y: 2000, width: 2000, height: 1000)])
        // Wider than the screens: the middle is used. One screen left of the main one.
        XCTAssertEqual(Wallpaper.parts(of: CGSize(width: 5000, height: 1000), over: [left, CGRect(x: -2000, y: 0, width: 2000, height: 1000)]),
                       [CGRect(x: 2500, y: 0, width: 2000, height: 1000), CGRect(x: 500, y: 0, width: 2000, height: 1000)])
        XCTAssertEqual(Wallpaper.parts(of: .zero, over: [left]), [])
        XCTAssertEqual(Wallpaper.parts(of: CGSize(width: 1, height: 1), over: []), [])
    }
}
