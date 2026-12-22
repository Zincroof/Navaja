import CoreGraphics
import Foundation

/// The parts of the small tools that need no screen, clipboard or running process.
enum QuickToolsCore {
    // MARK: Text Extractor

    struct TextLine: Equatable, Sendable {
        let text: String
        /// Vision's box: 0 to 1, with the origin at the bottom left.
        let box: CGRect
    }

    /// Puts recognized lines in reading order: rows from the top, and left to right within a row.
    static func readingOrder(_ lines: [TextLine]) -> String {
        var rows: [[TextLine]] = []
        for line in lines.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let first = rows.last?.first, abs(first.box.midY - line.box.midY) < min(first.box.height, line.box.height) / 2 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
        }.joined(separator: "\n")
    }

    // MARK: Pointer Jump

    struct Window: Equatable, Sendable {
        let pid: pid_t
        let layer: Int
        let alpha: Double
        let bounds: CGRect
    }

    /// The middle of the app's front window. `windows` comes front to back, as the system lists them.
    static func centerOfFrontWindow(pid: pid_t, in windows: [Window]) -> CGPoint? {
        windows.first {
            $0.pid == pid && $0.layer == 0 && $0.alpha > 0 && $0.bounds.width >= 80 && $0.bounds.height >= 60
        }.map { CGPoint(x: $0.bounds.midX, y: $0.bounds.midY) }
    }

    /// The same relative spot on the next display, in left to right order.
    static func pointOnNextDisplay(from point: CGPoint, displays: [CGRect]) -> CGPoint? {
        let ordered = displays.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
        guard ordered.count > 1, let index = ordered.firstIndex(where: { $0.contains(point) }) else { return nil }
        let from = ordered[index], to = ordered[(index + 1) % ordered.count]
        return CGPoint(x: to.minX + (point.x - from.minX) / from.width * to.width,
                       y: to.minY + (point.y - from.minY) / from.height * to.height)
    }

    // MARK: What's Using This

    struct FileUser: Identifiable, Equatable, Sendable {
        let pid: pid_t
        let command: String
        var paths: [String]
        var id: pid_t { pid }
    }

    /// Reads `lsof -F pcn`: a line with p starts a process, c is its name, n is an open file.
    static func fileUsers(lsof output: String) -> [FileUser] {
        var users: [FileUser] = []
        var pid: pid_t?
        for line in output.split(separator: "\n") {
            let value = String(line.dropFirst())
            switch line.first {
            case "p": pid = pid_t(value)
            case "c":
                if let pid { users.append(FileUser(pid: pid, command: value, paths: [])) }
            case "n":
                if let last = users.indices.last, users[last].pid == pid, !users[last].paths.contains(value) {
                    users[last].paths.append(value)
                }
            default: break
            }
        }
        return users.filter { !$0.paths.isEmpty }
    }

    // MARK: Image Converter

    /// The longest edge to write. Never larger than the original.
    static func longestEdge(width: Int, height: Int, limit: Int?) -> Int {
        let edge = max(width, height)
        return limit.map { min(max(1, $0), edge) } ?? edge
    }

    /// A free name next to the others: photo.jpg, photo-2.jpg, photo-3.jpg.
    static func freeName(base: String, ext: String, isTaken: (String) -> Bool) -> String {
        var name = "\(base).\(ext)"
        var number = 2
        while isTaken(name) {
            name = "\(base)-\(number).\(ext)"
            number += 1
        }
        return name
    }
}
