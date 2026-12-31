import Foundation

/// Pure-Foundation offline calculator and list-sum evaluator.
/// No network, no permissions, no background timers, and no NSExpression.
enum AutoCalculatorService {
    struct Evaluation: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case expression
            case listSum(count: Int)
            /// The whole sum, "5 mi = 8.04672 km".
            case conversion(detail: String)
        }

        let kind: Kind
        let value: Double
        let formatted: String
    }

    static func evaluate(_ raw: String) -> Evaluation? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if lines.count >= 2 {
            var values: [Double] = []
            values.reserveCapacity(lines.count)
            for line in lines {
                guard let number = parseStandaloneNumber(line) else {
                    return nil
                }
                values.append(number)
            }
            let total = values.reduce(0, +)
            guard total.isFinite else { return nil }
            return Evaluation(kind: .listSum(count: values.count), value: total, formatted: format(total))
        }

        if let result = calculate(lines[0]) { return Evaluation(kind: .expression, value: result, formatted: format(result)) }
        return UnitConverter.convert(lines[0]).map { Evaluation(kind: .conversion(detail: $0.detail), value: $0.value, formatted: $0.formatted) }
    }

    /// One line of math.
    static func calculate(_ line: String) -> Double? {
        var parser = ExpressionParser(input: normalizeExpression(line))
        guard let result = parser.parse(), result.isFinite else { return nil }
        return result
    }

    static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        let rounded = value.rounded()
        if abs(value - rounded) < 1e-10, abs(rounded) < 1e15 {
            let formatter = NumberFormatter()
            formatter.numberStyle = .decimal
            formatter.usesGroupingSeparator = true
            formatter.groupingSeparator = ","
            formatter.maximumFractionDigits = 0
            formatter.locale = Locale(identifier: "en_US_POSIX")
            return formatter.string(from: NSNumber(value: rounded)) ?? String(format: "%.0f", rounded)
        }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 6
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static func parseStandaloneNumber(_ text: String) -> Double? {
        var cleaned = text
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: " ", with: "")
        for symbol in ["$", "€", "£", "¥", "CAD", "USD", "EUR", "GBP"] {
            cleaned = cleaned.replacingOccurrences(of: symbol, with: "")
        }
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else {
            return nil
        }
        return value
    }

    private static func normalizeExpression(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: "×", with: "*")
        s = s.replacingOccurrences(of: "÷", with: "/")
        s = s.replacingOccurrences(of: "−", with: "-")
        s = s.replacingOccurrences(of: ",", with: "")
        s = s.replacingOccurrences(of: "_", with: "")
        for symbol in ["$", "€", "£", "¥"] {
            s = s.replacingOccurrences(of: symbol, with: "")
        }
        s = s.replacingOccurrences(of: #"%\s*of\s+"#, with: "%*", options: [.regularExpression, .caseInsensitive])
        // Handle trailing "=" gracefully (e.g. "125 * 1.13 =")
        while s.hasSuffix("=") || s.hasSuffix(" ") {
            s.removeLast()
        }
        return s
    }

    // Recursive-descent parser:
    // expr   := term (('+' | '-') term)*
    // term   := power (('*' | '/') power)*
    // power  := unary ('^' power)?
    // unary  := ('+' | '-') unary | postfix
    // postfix:= primary ('%')*
    // primary:= number | '(' expr ')'
    private struct ExpressionParser {
        let chars: [Character]
        var index: Int = 0
        var sawNumber: Bool = false
        var depth: Int = 0
        private let maxDepth: Int = 64
        /// The part just read is a plain percentage, such as 15%.
        private var isPercent = false

        init(input: String) {
            self.chars = Array(input)
        }

        mutating func parse() -> Double? {
            skipWhitespace()
            guard let value = parseExpression() else { return nil }
            skipWhitespace()
            guard index == chars.count, sawNumber else { return nil }
            return value
        }

        private mutating func skipWhitespace() {
            while index < chars.count, chars[index].isWhitespace {
                index += 1
            }
        }

        private mutating func peek() -> Character? {
            index < chars.count ? chars[index] : nil
        }

        private mutating func consume() -> Character {
            let c = chars[index]
            index += 1
            return c
        }

        private mutating func parseExpression() -> Double? {
            guard var lhs = parseTerm() else { return nil }
            while true {
                skipWhitespace()
                guard let op = peek(), op == "+" || op == "-" else { break }
                _ = consume()
                guard let rhs = parseTerm() else { return nil }
                // As on any calculator, 80 + 15% adds 15% of the 80.
                let change = isPercent ? lhs * rhs : rhs
                lhs = (op == "+") ? (lhs + change) : (lhs - change)
            }
            return lhs
        }

        private mutating func parseTerm() -> Double? {
            guard var lhs = parsePower() else { return nil }
            while true {
                skipWhitespace()
                guard let op = peek(), op == "*" || op == "/" else { break }
                _ = consume()
                guard let rhs = parsePower() else { return nil }
                if op == "/" {
                    guard rhs != 0 else { return nil }
                    lhs /= rhs
                } else {
                    lhs *= rhs
                }
                isPercent = false
            }
            return lhs
        }

        private mutating func parsePower() -> Double? {
            guard depth < maxDepth else { return nil }
            depth += 1
            defer { depth -= 1 }
            guard let base = parseUnary() else { return nil }
            skipWhitespace()
            if peek() == "^" {
                _ = consume()
                guard let exponent = parsePower() else { return nil }
                isPercent = false
                return pow(base, exponent)
            }
            return base
        }

        private mutating func parseUnary() -> Double? {
            guard depth < maxDepth else { return nil }
            depth += 1
            defer { depth -= 1 }
            skipWhitespace()
            if let op = peek(), op == "+" || op == "-" {
                _ = consume()
                guard let value = parseUnary() else { return nil }
                return op == "-" ? -value : value
            }
            return parsePostfix()
        }

        private mutating func parsePostfix() -> Double? {
            guard var value = parsePrimary() else { return nil }
            isPercent = false
            while true {
                skipWhitespace()
                if peek() == "%" {
                    _ = consume()
                    value /= 100.0
                    isPercent = true
                } else {
                    break
                }
            }
            return value
        }

        private mutating func parsePrimary() -> Double? {
            skipWhitespace()
            guard let c = peek() else { return nil }
            if c == "(" {
                guard depth < maxDepth else { return nil }
                depth += 1
                defer { depth -= 1 }
                _ = consume()
                guard let value = parseExpression() else { return nil }
                skipWhitespace()
                guard peek() == ")" else { return nil }
                _ = consume()
                return value
            }
            return parseNumber()
        }

        private mutating func parseNumber() -> Double? {
            let start = index
            var sawDot = false
            while let c = peek() {
                if c.isASCII && c.isNumber {
                    index += 1
                } else if c == "." && !sawDot {
                    sawDot = true
                    index += 1
                } else {
                    break
                }
            }
            guard index > start else { return nil }
            let token = String(chars[start..<index])
            guard let value = Double(token) else { return nil }
            sawNumber = true
            return value
        }
    }
}
