import Foundation

/// Finds a snippet's short code in what is being typed. Remembers only the last few letters, in memory.
struct SnippetExpander {
    struct Match: Equatable {
        let index: Int
        /// How many letters to take back.
        let delete: Int
        /// Typed after the code, to put back.
        let suffix: String
    }

    private static let longest = 48
    private(set) var typed = ""

    mutating func reset() { typed = "" }
    mutating func deleteBackward() { if !typed.isEmpty { typed.removeLast() } }

    /// A code that starts with a sign, such as ;addr, counts at once. A plain word counts only after a space or
    /// a punctuation mark, so it never cuts a longer word short.
    mutating func type(_ text: String, codes: [String]) -> Match? {
        var found: (match: Match, length: Int)?
        let before = typed
        typed = String((typed + text).suffix(Self.longest))
        for (index, code) in codes.enumerated() where !code.isEmpty && code.count > found?.length ?? 0 {
            if Self.isWord(code) {
                guard text.count == 1, let end = text.first, !end.isLetter, !end.isNumber, before.hasSuffix(code) else { continue }
                if let previous = before.dropLast(code.count).last, previous.isLetter || previous.isNumber { continue }
                found = (Match(index: index, delete: code.count + 1, suffix: text), code.count)
            } else if typed.hasSuffix(code) {
                found = (Match(index: index, delete: code.count, suffix: ""), code.count)
            }
        }
        if found != nil { typed = "" }
        return found?.match
    }

    static func isWord(_ code: String) -> Bool { code.first.map { $0.isLetter || $0.isNumber } ?? false }

    enum Problem: Equatable { case same(String), hidden(by: String) }

    /// Why a code would not work: another has it too, or a shorter one always comes first.
    static func problem(with index: Int, codes: [String]) -> Problem? {
        let code = codes[index]
        guard !code.isEmpty else { return nil }
        for (other, one) in codes.enumerated() where other != index && !one.isEmpty {
            if one == code { return .same(one) }
            if !isWord(one), code.dropLast().contains(one) { return .hidden(by: one) }
        }
        return nil
    }

    /// {date}, {time} and {clipboard} filled in, and how far back {cursor} is from the end.
    static func fill(_ text: String, date: String, time: String, clipboard: String) -> (text: String, back: Int) {
        var result = "", rest = Substring(text), cursor: Int?
        while let start = rest.firstIndex(of: "{") {
            result += rest[..<start]
            rest = rest[start...]
            if rest.hasPrefix("{date}") { result += date; rest = rest.dropFirst(6) }
            else if rest.hasPrefix("{time}") { result += time; rest = rest.dropFirst(6) }
            else if rest.hasPrefix("{clipboard}") { result += clipboard; rest = rest.dropFirst(11) }
            else if rest.hasPrefix("{cursor}") { cursor = cursor ?? result.count; rest = rest.dropFirst(8) }
            else { result += "{"; rest = rest.dropFirst() }
        }
        result += rest
        return (result, cursor.map { result.count - $0 } ?? 0)
    }
}
