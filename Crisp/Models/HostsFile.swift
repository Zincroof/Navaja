import Foundation

/// The hosts file: which address a name goes to. Lines that are not changed stay exactly as they are.
struct HostsFile: Equatable {
    struct Entry: Equatable {
        var isOn: Bool
        var address: String
        var names: [String]
        /// After the names, with its #.
        var note = ""
    }

    struct Line: Equatable, Identifiable {
        let id: Int
        /// As it is in the file. Nil once changed.
        var raw: String?
        var entry: Entry?

        var text: String {
            if let raw { return raw }
            guard let entry else { return "" }
            return (entry.isOn ? "" : "# ") + entry.address + "\t" + entry.names.joined(separator: " ") + (entry.note.isEmpty ? "" : " " + entry.note)
        }
    }

    /// What the list shows as one: a blocked site has a line for each kind of address.
    struct Row: Identifiable, Equatable {
        let id: Int
        let lines: [Int]
        let entry: Entry
        var isBlocked: Bool { HostsFile.blocking.contains(entry.address) }
        /// macOS needs these.
        var isSystem: Bool { entry.names.contains { ["localhost", "broadcasthost"].contains($0.lowercased()) } }
    }

    static let blocking = ["0.0.0.0", "::"]
    private(set) var lines: [Line]
    private var next: Int

    init(_ text: String) {
        lines = text.components(separatedBy: "\n").enumerated().map { Line(id: $0.offset, raw: $0.element, entry: Self.parse($0.element)) }
        next = lines.count
    }

    var text: String { lines.map(\.text).joined(separator: "\n") }

    static func parse(_ line: String) -> Entry? {
        var rest = line.trimmingCharacters(in: .whitespaces), isOn = true
        if rest.hasPrefix("#") {
            isOn = false
            rest = rest.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
        }
        var note = ""
        if let mark = rest.firstIndex(of: "#") {
            note = String(rest[mark...])
            rest = String(rest[..<mark])
        }
        let words = rest.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > 1, isAddress(words[0]), words.dropFirst().allSatisfy(isName) else { return nil }
        return Entry(isOn: isOn, address: words[0], names: Array(words.dropFirst()), note: note)
    }

    static func isAddress(_ text: String) -> Bool {
        let bare = text.split(separator: "%", maxSplits: 1).first.map(String.init) ?? ""
        guard text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".:%".contains($0)) }) else { return false }
        var four = in_addr(), six = in6_addr()
        return inet_pton(AF_INET, bare, &four) == 1 || inet_pton(AF_INET6, bare, &six) == 1
    }

    static func isName(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 253 && !text.hasPrefix(".") && !text.hasPrefix("-") && !text.contains("..")
            && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-_".contains($0)) }
    }

    /// "https://www.example.com/page" to "www.example.com".
    static func name(from typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let start = text.range(of: "://") { text = String(text[start.upperBound...]) }
        text = String(text.prefix { !"/:?#".contains($0) })
        return isName(text) ? text : nil
    }

    var rows: [Row] {
        var rows: [Row] = [], blocked: [String: Int] = [:]
        for line in lines {
            guard let entry = line.entry else { continue }
            if Self.blocking.contains(entry.address) {
                let key = "\(entry.isOn) \(entry.names.joined(separator: " "))"
                if let index = blocked[key] {
                    rows[index] = Row(id: rows[index].id, lines: rows[index].lines + [line.id], entry: rows[index].entry)
                    continue
                }
                blocked[key] = rows.count
            }
            rows.append(Row(id: line.id, lines: [line.id], entry: entry))
        }
        return rows
    }

    mutating func set(_ row: Row, isOn: Bool) {
        for index in lines.indices where row.lines.contains(lines[index].id) && lines[index].entry?.isOn != isOn {
            lines[index].entry?.isOn = isOn
            lines[index].raw = nil
        }
    }

    mutating func remove(_ row: Row) { lines.removeAll { row.lines.contains($0.id) } }

    /// Also the name with www, which is a separate one.
    mutating func block(_ name: String) {
        let names = name.hasPrefix("www.") || name.split(separator: ".").count != 2 ? [name] : [name, "www." + name]
        for address in Self.blocking { append(Entry(isOn: true, address: address, names: names)) }
    }

    mutating func point(_ name: String, to address: String) { append(Entry(isOn: true, address: address, names: [name])) }

    private mutating func append(_ entry: Entry) {
        let line = Line(id: next, raw: nil, entry: entry)
        next += 1
        // Before the empty end of the last line.
        if lines.last?.raw == "" { lines.insert(line, at: lines.count - 1) } else { lines += [line, Line(id: next, raw: "", entry: nil)]; next += 1 }
    }

    /// Puts the text in place in one step, keeps the first file once, and has macOS read the new one. Nil if it is too long.
    static func saveCommand(_ text: String, path: String = "/etc/hosts") -> String? {
        let data = Data(text.utf8)
        guard data.count <= 96 * 1024, !path.contains("'") else { return nil }
        return """
        set -eu
        [ -e '\(path).before-navaja' ] || /bin/cp -p '\(path)' '\(path).before-navaja'
        stage=$(/usr/bin/mktemp '\(path).navaja.XXXXXXXX')
        trap '/bin/rm -f "$stage"' EXIT
        /usr/bin/printf '%s' '\(data.base64EncodedString())' | /usr/bin/base64 -D > "$stage"
        /bin/chmod 644 "$stage"
        /bin/mv -f "$stage" '\(path)'
        /usr/bin/dscacheutil -flushcache || true
        /usr/bin/killall -HUP mDNSResponder || true
        """
    }
}
