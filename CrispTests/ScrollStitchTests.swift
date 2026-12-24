import CoreGraphics
import XCTest

final class ScrollStitchTests: XCTestCase {
    private let width = 600, height = 500

    /// A page with lines of made-up text, some empty space and a few pictures.
    private func page(_ tall: Int, seed: UInt64 = 7, everyLineSame: Bool = false) -> [UInt8] {
        var pixels = [UInt8](repeating: 255, count: width * tall * 4), random = seed
        func next(_ limit: Int) -> Int { random = random &* 6364136223846793005 &+ 1442695040888963407; return Int(random >> 33) % limit }
        func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ gray: UInt8) {
            for row in y..<min(y + h, tall) { for column in x..<min(x + w, width) { for c in 0..<3 { pixels[(row * width + column) * 4 + c] = gray } } }
        }
        var y = 12
        while y < tall {
            if everyLineSame { box(20, y, 300, 10, 40); y += 24; continue }
            switch next(9) {
            case 0: y += 90
            case 1: box(40, y, 380, 70, UInt8(60 + next(120))); box(80 + next(200), y + 10, 90, 40, UInt8(next(255))); y += 90
            default:
                var x = 20
                while x < 520 { let w = 8 + next(50); box(x, y, w, 10, UInt8(20 + next(60))); x += w + 7 }
                y += 22
            }
        }
        return pixels
    }

    private func picture(_ pixels: [UInt8], _ tall: Int) -> CGImage {
        CGImage(width: width, height: tall, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    /// What the window shows, with bars that stay and a scroll bar that moves.
    private func view(_ page: [UInt8], at y: Int, top: Int = 0, bottom: Int = 0) -> [UInt8] {
        let line = width * 4
        var shown = Array(page[(y * line)..<((y + height) * line)])
        for row in 0..<height {
            if row < top || row >= height - bottom { for x in 0..<width { for c in 0..<3 { shown[row * line + x * 4 + c] = (x / 30) % 2 == 0 ? 90 : 200 } } }
            if row > y / 10, row < y / 10 + 40 { for x in (width - 8)..<width { for c in 0..<3 { shown[row * line + x * 4 + c] = 120 } } }
        }
        return shown
    }

    private func rows(_ pixels: [UInt8]) -> ScrollRows { pixels.withUnsafeBytes { ScrollRows($0.baseAddress!, width: width, height: height, bytesPerRow: width * 4)! } }

    private func stitch(_ page: [UInt8], _ places: [Int], top: Int = 0, bottom: Int = 0) -> (CGImage?, [ScrollCollector.Status]) {
        let collector = ScrollCollector()
        let status = places.map { y in let shown = view(page, at: y, top: top, bottom: bottom); return collector.add(rows(shown)) { self.picture(shown, self.height) } }
        return (collector.finish(), status)
    }

    /// Rows that differ from the page itself, without the bars and the scroll bar.
    private func wrongRows(_ picture: CGImage, _ page: [UInt8], from: Int, to: Int) -> Int {
        let data = picture.dataProvider!.data! as Data, line = picture.bytesPerRow
        return (from..<to).filter { y in stride(from: 0, to: width - 20, by: 3).contains { x in abs(Int(data[y * line + x * 4]) - Int(page[(y * width + x) * 4])) > 2 } }.count
    }

    func testMovement() {
        let page = page(3000)
        func find(_ a: Int, _ b: Int, top: Int = 0, bottom: Int = 0) -> ScrollMatch {
            ScrollMatch.find(rows(view(page, at: a, top: top, bottom: bottom)), rows(view(page, at: b, top: top, bottom: bottom)))
        }
        // A bar can look larger than it is when the page beside it happens to look the same. That changes nothing.
        func check(_ match: ScrollMatch, _ rows: Int, top: Int = 0, bottom: Int = 0, line: UInt = #line) {
            guard case .moved(let moved, let foundTop, let foundBottom) = match else { return XCTFail("\(match)", line: line) }
            XCTAssertEqual(moved, rows, line: line)
            XCTAssertGreaterThanOrEqual(foundTop, top, line: line)
            XCTAssertGreaterThanOrEqual(foundBottom, bottom, line: line)
        }
        XCTAssertEqual(find(100, 100), .still)
        check(find(100, 101), 1)
        check(find(100, 373), 273)
        check(find(100, 220, top: 60, bottom: 40), 120, top: 60, bottom: 40)
        XCTAssertEqual(find(100, 1900), .lost)
        XCTAssertEqual(find(500, 300), .lost)
    }

    func testLongPicture() throws {
        let page = page(4000)
        let (picture, status) = stitch(page, Array(stride(from: 0, through: 3400, by: 85)) + [3437])
        let long = try XCTUnwrap(picture)
        XCTAssertEqual(long.height, 3437 + height)
        XCTAssertFalse(status.contains(.lost))
        XCTAssertEqual(wrongRows(long, page, from: 0, to: 3937), 0)
    }

    func testBarsAreThereOnce() throws {
        let page = page(3000)
        let long = try XCTUnwrap(stitch(page, Array(stride(from: 0, through: 1800, by: 150)), top: 60, bottom: 40).0)
        XCTAssertEqual(long.height, 1800 + height)
        XCTAssertEqual(wrongRows(long, page, from: 60, to: 1800 + height - 40), 0)
        XCTAssertGreaterThan(wrongRows(long, page, from: 1800 + height - 40, to: 1800 + height), 30)
    }

    func testBackAndForthAndTooFast() throws {
        let page = page(4000)
        // Back up again on the way, then a jump too far, then back to where it can go on.
        let (picture, status) = stitch(page, [0, 120, 60, 0, 120, 250, 2500, 300, 420, 600])
        XCTAssertEqual(status.enumerated().filter { $0.element == .lost }.map(\.offset), [6])
        let long = try XCTUnwrap(picture)
        XCTAssertEqual(long.height, 600 + height)
        XCTAssertEqual(wrongRows(long, page, from: 0, to: 600 + height), 0)
    }

    func testNoScrollingAndOddPages() throws {
        XCTAssertEqual(try XCTUnwrap(stitch(page(900), [0, 0, 0]).0).height, height)
        XCTAssertNil(ScrollCollector().finish())
        let blank = [UInt8](repeating: 255, count: width * 2000 * 4)
        XCTAssertEqual(try XCTUnwrap(stitch(blank, [0]).0).height, height)
        // Lines that are all the same fit in many places. The smallest step is taken, and nothing breaks.
        XCTAssertNotNil(stitch(page(2000, everyLineSame: true), [0, 10, 20, 30]).0)
        XCTAssertNil([UInt8](repeating: 0, count: 400).withUnsafeBytes { ScrollRows($0.baseAddress!, width: 10, height: 10, bytesPerRow: 40) })
    }

    func testBackdrop() throws {
        let picture = picture(page(500), 500)
        XCTAssertEqual(Backdrop().draw(picture)?.width, 600)
        let backdrop = Backdrop(style: .ocean, padding: 0.1), made = try XCTUnwrap(backdrop.draw(picture))
        XCTAssertEqual([made.width, made.height], [700, 600])
        let data = made.dataProvider!.data! as Data
        // The background's first color in the corner, and the picture's white near its edge.
        XCTAssertEqual(Double(data[2]), 0.98 * 255, accuracy: 4)
        let inside = 300 * made.bytesPerRow + 55 * 4
        XCTAssertEqual([data[inside], data[inside + 1], data[inside + 2]], [255, 255, 255])
        XCTAssertEqual(Backdrop(style: .mint, padding: 40).checked.padding, 0.1)
        for style in Backdrop.Style.allCases where style != .none { XCTAssertNotNil(Backdrop(style: style, isRounded: false, hasShadow: false).draw(picture)) }
    }
}
