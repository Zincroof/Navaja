import XCTest

final class RadialMenuTests: XCTestCase {
    func testDirections() {
        for count in 1...RadialMenu.most {
            for index in 0..<count {
                let place = RadialMenu.offset(of: index, count: count)
                XCTAssertEqual(RadialMenu.item(at: place.width, place.height, count: count), index, "\(index) of \(count)")
                // The direction counts, not how far.
                XCTAssertEqual(RadialMenu.item(at: place.width * 20, place.height * 20, count: count), index)
            }
        }
        XCTAssertEqual(RadialMenu.item(at: 0, -100, count: 4), 0)
        XCTAssertEqual(RadialMenu.item(at: 100, 0, count: 4), 1)
        XCTAssertEqual(RadialMenu.item(at: 0, 100, count: 4), 2)
        XCTAssertEqual(RadialMenu.item(at: -100, 0, count: 4), 3)
        // Just left of the top is still the first one.
        XCTAssertEqual(RadialMenu.item(at: -20, -100, count: 4), 0)
        XCTAssertNil(RadialMenu.item(at: 20, 20, count: 4))
        XCTAssertNil(RadialMenu.item(at: 100, 100, count: 0))
    }

    func testLettingGo() {
        XCTAssertEqual(RadialMenu.release(over: 2, after: 0.1), .choose(2))
        XCTAssertEqual(RadialMenu.release(over: nil, after: 0.1), .stay)
        XCTAssertEqual(RadialMenu.release(over: nil, after: 1), .close)
    }

    func testStayingOnScreen() {
        let area = CGRect(x: 0, y: 50, width: 1400, height: 800)
        XCTAssertEqual(RadialMenu.center(for: CGPoint(x: 700, y: 400), in: area), CGPoint(x: 700, y: 400))
        XCTAssertEqual(RadialMenu.center(for: CGPoint(x: 5, y: 849), in: area), CGPoint(x: 150, y: 700))
        XCTAssertEqual(RadialMenu.center(for: CGPoint(x: 5, y: 5), in: CGRect(x: 0, y: 0, width: 200, height: 200)), CGPoint(x: 100, y: 100))
    }

    func testReading() throws {
        let json = #"[{"id":"\#(UUID().uuidString)","kind":"app","value":"com.apple.finder"},{"id":"\#(UUID().uuidString)","kind":"hologram","value":"x"},{"kind":"action"},{"id":"\#(UUID().uuidString)","kind":"action","value":"flyToMoon"},{"id":"\#(UUID().uuidString)","kind":"action","value":"radialMenu"}]"#
        XCTAssertEqual(RadialItem.read(Data(json.utf8)).map(\.value), ["com.apple.finder"])
        XCTAssertEqual(RadialItem.read(try JSONEncoder().encode(RadialItem.first)), RadialItem.first)
        XCTAssertEqual(RadialItem.read(Data("no".utf8)), [])
        XCTAssertEqual(RadialItem.read(try JSONEncoder().encode((0..<20).map { RadialItem(kind: .file, value: "\($0)") })).count, RadialMenu.most)
    }

    func testWebsites() {
        XCTAssertEqual(RadialItem.web(" example.com/a ")?.value, "https://example.com/a")
        XCTAssertEqual(RadialItem.web("http://localhost:3000")?.value, "http://localhost:3000")
        for no in ["", "word", "file:///etc/hosts", "javascript://a.b"] { XCTAssertNil(RadialItem.web(no), no) }
    }
}
