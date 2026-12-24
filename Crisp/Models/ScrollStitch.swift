import CoreGraphics
import Foundation

/// A picture boiled down to a few brightness values for each row, to see how far it scrolled.
struct ScrollRows: Sendable {
    static let columns = 48

    let height: Int
    /// `columns` values for each row, from 0 to 4080.
    let values: [Int16]
    /// How much each row differs from the one above. The sum of all rows before it.
    private let change: [Int]

    /// Four bytes a pixel. The right edge is left out, because a scroll bar moves there.
    init?(_ bytes: UnsafeRawPointer, width: Int, height: Int, bytesPerRow: Int) {
        let used = width - max(width / 40, 16), step = max(1, width / 800)
        guard used >= Self.columns, height > 0 else { return nil }
        self.height = height
        var values = [Int16](repeating: 0, count: height * Self.columns)
        let edges = (0...Self.columns).map { $0 * used / Self.columns }
        for y in 0..<height {
            let row = bytes.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for column in 0..<Self.columns {
                var sum = 0, count = 0, x = edges[column]
                while x < edges[column + 1] {
                    sum += Int(row[x * 4]) + 2 * Int(row[x * 4 + 1]) + Int(row[x * 4 + 2])
                    count += 4
                    x += step
                }
                values[y * Self.columns + column] = Int16(sum * 16 / count)
            }
        }
        self.values = values
        var change = [0], total = 0
        for y in 0..<height {
            if y > 0 { total += Self.difference(values, y, values, y - 1) }
            change.append(total)
        }
        self.change = change
    }

    static func difference(_ a: [Int16], _ y: Int, _ b: [Int16], _ z: Int) -> Int {
        a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in difference(a.baseAddress! + y * columns, b.baseAddress! + z * columns) } }
    }

    fileprivate static func difference(_ a: UnsafePointer<Int16>, _ b: UnsafePointer<Int16>) -> Int {
        var sum: Int32 = 0
        for i in 0..<columns { sum &+= Int32(abs(a[i] &- b[i])) }
        return Int(sum)
    }

    fileprivate func change(_ rows: Range<Int>) -> Int { change[rows.upperBound] - change[rows.lowerBound] }

    /// The same all along the row and like the row above: empty space.
    fileprivate func isEmpty(_ y: Int) -> Bool {
        let row = values[y * Self.columns..<(y + 1) * Self.columns]
        return Int(row.max()!) - Int(row.min()!) < 32 && change[y + 1] - change[y] < Self.columns * 16
    }
}

enum ScrollMatch: Equatable {
    case still
    /// Up by `rows`, while a bar at the top and one at the bottom stayed where they are.
    case moved(rows: Int, top: Int, bottom: Int)
    case lost

    /// How far what `old` shows has moved up in `new`.
    static func find(_ old: ScrollRows, _ new: ScrollRows) -> ScrollMatch {
        let height = old.height
        guard new.height == height, height >= 40 else { return .lost }
        func stays(_ y: Int) -> Bool { ScrollRows.difference(old.values, y, new.values, y) < ScrollRows.columns * 12 }
        // Bars that do not scroll, with the empty space beside them left to the page.
        let most = height * 35 / 100
        var top = 0, y = 0
        while y < height, stays(y) { if y < most, !new.isEmpty(y) { top = y + 1 }; y += 1 }
        if y == height { return .still }
        var bottom = 0
        y = 0
        while y < most, stays(height - 1 - y) { if !new.isEmpty(height - 1 - y) { bottom = y + 1 }; y += 1 }

        let page = height - top - bottom, overlap = max(24, page / 8)
        guard page > overlap else { return .lost }
        var scores: [Double] = []
        old.values.withUnsafeBufferPointer { a in
            new.values.withUnsafeBufferPointer { b in
                for shift in 0...(page - overlap) {
                    let rows = page - shift
                    let detail = (old.change(top + shift..<top + shift + rows) + new.change(top..<top + rows)) / 2
                    guard detail > ScrollRows.columns * 200 else { scores.append(.infinity); continue }
                    // Far off already after a part of it: no need for the rest.
                    let limit = detail / 2
                    var sum = 0, row = top
                    while row < top + rows, sum <= limit {
                        sum += ScrollRows.difference(a.baseAddress! + (row + shift) * ScrollRows.columns, b.baseAddress! + row * ScrollRows.columns)
                        row += 1
                    }
                    scores.append(Double(sum) / Double(detail))
                }
            }
        }
        // The smallest movement that fits, as rows that repeat fit more than once.
        guard let best = scores.min(), best < 0.25, let shift = scores.firstIndex(where: { $0 <= best + 0.02 }) else { return .lost }
        return shift == 0 ? .still : .moved(rows: shift, top: top, bottom: bottom)
    }
}

/// Puts pictures of a scrolling page together into one long picture.
final class ScrollCollector {
    enum Status: Equatable { case fine, lost, full }
    static let longest = 30_000

    private var reference: ScrollRows?
    private var kept: [(picture: CGImage, shift: Int)] = []
    private var bottom = Int.max
    /// The furthest picture since the last kept one. Made into an image only if it is needed.
    private var next: (rows: ScrollRows, shift: Int, bottom: Int, picture: () -> CGImage?)?
    private var total = 0

    /// Of the picture so far.
    var height: Int { (reference?.height ?? 0) + total + (next?.shift ?? 0) }

    func add(_ rows: ScrollRows, picture: @escaping () -> CGImage?) -> Status {
        guard let old = reference else {
            if let picture = picture() {
                kept = [(picture, 0)]
                reference = rows
            }
            return .fine
        }
        switch ScrollMatch.find(old, rows) {
        case .still: break
        case .moved(let shift, _, let bottom):
            if shift > next?.shift ?? 0 { next = (rows, shift, bottom, picture) }
            // Keeping few pictures saves memory, but they have to overlap well.
            if shift * 5 > old.height * 2 { keep() }
        case .lost:
            guard next != nil else { return .lost }
            keep()
            return add(rows, picture: picture)
        }
        return height >= Self.longest ? .full : .fine
    }

    private func keep() {
        defer { next = nil }
        guard let next, let picture = next.picture() else { return }
        kept.append((picture, next.shift))
        total += next.shift
        bottom = min(bottom, next.bottom)
        reference = next.rows
    }

    func finish() -> CGImage? {
        keep()
        guard let first = kept.first?.picture, kept.count > 1, let last = kept.last?.picture else { return kept.first?.picture }
        let width = first.width, tall = first.height, all = tall + total, bar = min(bottom, tall - 1)
        guard let context = CGContext(data: nil, width: width, height: all, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .none
        func draw(_ picture: CGImage, _ rows: Range<Int>, at y: Int) {
            guard !rows.isEmpty, let part = picture.cropping(to: CGRect(x: 0, y: rows.lowerBound, width: width, height: rows.count)) else { return }
            context.draw(part, in: CGRect(x: 0, y: all - y - rows.count, width: width, height: rows.count))
        }
        draw(first, 0..<tall - bar, at: 0)
        var y = tall - bar
        for (picture, shift) in kept.dropFirst() {
            draw(picture, tall - bar - shift..<tall - bar, at: y)
            y += shift
        }
        draw(last, tall - bar..<tall, at: y)
        return context.makeImage()
    }
}
