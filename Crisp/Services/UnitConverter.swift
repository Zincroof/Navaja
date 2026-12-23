import Foundation

/// Converts "5 miles in km", "5'10\" to cm", "1/2 cup in ml" or "how many feet in a mile".
/// Without a unit to convert to, it picks the usual one: "70 f" gives °C.
enum UnitConverter {
    enum Dimension: Sendable { case length, weight, temperature, volume, area, speed, time, data, dataRate, energy, power, pressure, angle, fuel }

    struct Unit: Equatable, Sendable {
        let dimension: Dimension
        let symbol: String
        let factor: Double
        var offset = 0.0
        /// More of it is less of the base unit: miles per gallon against litres per 100 km.
        var isInverse = false

        func toBase(_ value: Double) -> Double { isInverse ? factor / value : (value + offset) * factor }
        func fromBase(_ base: Double) -> Double { isInverse ? factor / base : base / factor - offset }
    }

    struct Conversion: Equatable, Sendable {
        let value: Double
        let formatted: String
        /// "180 cm = 5 ft 10.9 in"
        let detail: String
    }

    static func convert(_ raw: String) -> Conversion? {
        guard raw.count <= 80, raw.contains(where: \.isLetter) || raw.contains("'") || raw.contains("°"),
              !raw.contains(where: { "$€£¥".contains($0) }) else { return nil }
        var text = raw.replacingOccurrences(of: "→", with: " to ").replacingOccurrences(of: "->", with: " to ")
            .replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "′", with: "'")
            .replacingOccurrences(of: "”", with: "\"").replacingOccurrences(of: "″", with: "\"")
            .replacingOccurrences(of: "−", with: "-")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let last = text.last, "=? ".contains(last) { text.removeLast() }
        for start in ["convert ", "what is ", "what's "] where text.lowercased().hasPrefix(start) { text.removeFirst(start.count) }

        let isQuestion = text.lowercased().hasPrefix("how many ")
        if isQuestion { text.removeFirst("how many ".count) }
        let words = text.components(separatedBy: " ")
        // "in" is also inches, so every place it could split is tried.
        for index in words.indices.dropFirst().dropLast() where ["to", "in", "into", "as"].contains(words[index].lowercased()) {
            var from = words[..<index].joined(separator: " "), to = words[(index + 1)...].joined(separator: " ")
            if isQuestion { swap(&from, &to) }
            if let quantity = quantity(from), let result = result(quantity, to) { return result }
        }
        guard !isQuestion, let quantity = quantity(text), let usual = usual[quantity.unit.symbol] else { return nil }
        return result(quantity, usual)
    }

    // MARK: - Reading

    private struct Quantity {
        let value: Double
        let unit: Unit
        let text: String
    }

    private static func result(_ quantity: Quantity, _ target: String) -> Conversion? {
        guard let to = unit(target) else { return nil }
        var from = quantity.unit
        // "8 oz to ml" means fluid ounces.
        if from.symbol == "oz", to.dimension == .volume, let fluid = unit("fl oz") { from = fluid }
        guard from.dimension == to.dimension else { return nil }
        let base = from.toBase(quantity.value)
        let value = to.fromBase(base)
        guard value.isFinite, from.dimension != .temperature || base >= -1e-9 else { return nil }
        let formatted = "\(format(value)) \(to.symbol)"
        var detail = "\(from == quantity.unit ? quantity.text : "\(format(quantity.value)) \(from.symbol)") = \(formatted)"
        if to.symbol == "ft", value >= 1, value < 100, let split = feetAndInches(value) { detail += " (\(split))" }
        return Conversion(value: value, formatted: formatted, detail: detail)
    }

    static func feetAndInches(_ feet: Double) -> String? {
        let tenths = (feet * 120).rounded()
        let inches = tenths.truncatingRemainder(dividingBy: 120) / 10
        return inches == 0 ? nil : "\(Int(tenths / 120)) ft \(format(inches)) in"
    }

    private static func quantity(_ text: String) -> Quantity? {
        // The longest unit first, so "5 sq ft" is not "5 sq" feet.
        for index in text.indices.dropFirst() {
            guard let unit = unit(String(text[index...])), let value = number(String(text[..<index])) else { continue }
            return Quantity(value: value, unit: unit, text: "\(format(value)) \(unit.symbol)")
        }
        for start in ["a ", "an ", "one "] where text.lowercased().hasPrefix(start) {
            if let unit = unit(String(text.dropFirst(start.count))) { return Quantity(value: 1, unit: unit, text: "1 \(unit.symbol)") }
        }
        // "5 ft 10 in", "5'10", "8 lb 3 oz", "1 h 30 min"
        guard let match = text.wholeMatch(of: /(-?)([\d.,]+) ?([^\d]+?) ?([\d.]+) ?([^\d.]*)/),
              let large = unit(String(match.3)), let first = number(String(match.2)), let second = number(String(match.4)) else { return nil }
        let name = match.5.isEmpty && large.symbol == "ft" ? "in" : String(match.5)
        guard let small = unit(name), small.dimension == large.dimension, small.factor < large.factor,
              large.dimension != .temperature, !large.isInverse, !small.isInverse else { return nil }
        let total = (first + small.toBase(second) / large.factor) * (match.1.isEmpty ? 1 : -1)
        return Quantity(value: total, unit: large, text: "\(match.1)\(format(first)) \(large.symbol) \(format(second)) \(small.symbol)")
    }

    /// Also math, "(2 + 3) * 4", and a mixed fraction, "1 1/2".
    private static func number(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if let match = text.wholeMatch(of: /(\d+) (\d+)\/(\d+)/), let whole = Double(match.1), let top = Double(match.2), let bottom = Double(match.3), bottom > 0 {
            return whole + top / bottom
        }
        return AutoCalculatorService.calculate(text)
    }

    /// Up to 6 digits, and never fewer than two decimals.
    static func format(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        formatter.usesGroupingSeparator = true
        formatter.usesSignificantDigits = true
        let whole = value == 0 ? 1 : max(1, Int(log10(abs(value)).rounded(.down)) + 1)
        formatter.maximumSignificantDigits = min(15, max(6, whole + 2))
        return formatter.string(from: NSNumber(value: value == 0 ? 0 : value)) ?? String(value)
    }

    // MARK: - Units

    static func unit(_ raw: String) -> Unit? {
        var name = raw.trimmingCharacters(in: .whitespaces)
        for (old, new) in [("²", "2"), ("³", "3"), ("°", ""), (".", "")] { name = name.replacingOccurrences(of: old, with: new) }
        guard !name.isEmpty else { return nil }
        // MB is megabytes and Mb megabits, so the exact spelling comes first.
        if let exact = exact[name] { return exact }
        name = name.lowercased()
        for (old, new) in [("square ", "sq "), ("cubic ", "cu "), ("degrees ", ""), ("degree ", ""), (" per ", "/"), ("metre", "meter"), ("litre", "liter")] {
            name = name.replacingOccurrences(of: old, with: new)
        }
        return named[name]
    }

    /// Units with the names people type, by dimension. The first of two with the same lowercase name wins.
    private static let table: [(Unit, [String])] = {
        func list(_ dimension: Dimension, _ units: [(String, Double, [String])]) -> [(Unit, [String])] {
            units.map { (Unit(dimension: dimension, symbol: $0.0, factor: $0.1), $0.2) }
        }
        let bytes: [(String, Double, String)] = [("K", 1e3, "kilo"), ("M", 1e6, "mega"), ("G", 1e9, "giga"), ("T", 1e12, "tera"), ("P", 1e15, "peta")]
        let binary: [(String, Double, String)] = [("Ki", 1024, "kibi"), ("Mi", 1_048_576, "mebi"), ("Gi", 1_073_741_824, "gibi"), ("Ti", 1_099_511_627_776, "tebi")]
        var all = list(.length, [
            ("m", 1, ["meter"]), ("km", 1000, ["kilometer", "k"]), ("cm", 0.01, ["centimeter"]), ("mm", 0.001, ["millimeter"]),
            ("µm", 1e-6, ["um", "micrometer", "micron"]), ("nm", 1e-9, ["nanometer"]),
            ("mi", 1609.344, ["mile"]), ("yd", 0.9144, ["yard", "yds"]), ("ft", 0.3048, ["foot", "feet", "'"]),
            ("in", 0.0254, ["inch", "inches", "\"", "''"]), ("nmi", 1852, ["nautical mile"]), ("ly", 9.4607304725808e15, ["light year", "light-year"])
        ])
        all += list(.weight, [
            ("kg", 1, ["kilogram", "kilo", "kgs"]), ("g", 0.001, ["gram"]), ("mg", 1e-6, ["milligram"]), ("t", 1000, ["tonne", "metric ton"]),
            ("lb", 0.45359237, ["lbs", "pound"]), ("oz", 0.028349523125, ["ounce"]), ("st", 6.35029318, ["stone"]),
            ("US ton", 907.18474, ["ton", "short ton"]), ("long ton", 1016.0469088, ["uk ton"])
        ])
        all += [
            (Unit(dimension: .temperature, symbol: "°C", factor: 1, offset: 273.15), ["c", "celsius", "centigrade"]),
            (Unit(dimension: .temperature, symbol: "°F", factor: 5.0 / 9, offset: 459.67), ["f", "fahrenheit"]),
            (Unit(dimension: .temperature, symbol: "K", factor: 1), ["kelvin"])
        ]
        all += list(.volume, [
            ("L", 1, ["liter"]), ("mL", 0.001, ["milliliter", "cc", "cu cm", "cm3"]), ("cL", 0.01, ["centiliter"]), ("dL", 0.1, ["deciliter"]),
            ("m³", 1000, ["m3", "cu m", "cu meter"]), ("cu ft", 28.316846592, ["ft3", "cu feet", "cu foot"]), ("cu in", 0.016387064, ["in3", "cu inch", "cu inches"]),
            ("US gal", 3.785411784, ["gal", "gallon", "us gallon"]), ("US qt", 0.946352946, ["qt", "quart"]), ("US pt", 0.473176473, ["pt", "pint"]),
            ("US cups", 0.2365882365, ["cup"]), ("US fl oz", 0.0295735295625, ["fl oz", "floz", "fluid ounce"]),
            ("tbsp", 0.01478676478125, ["tablespoon"]), ("tsp", 0.00492892159375, ["teaspoon"]),
            ("UK gal", 4.54609, ["uk gallon", "imperial gal", "imperial gallon"]), ("UK pt", 0.56826125, ["uk pint", "imperial pint"])
        ])
        all += list(.area, [
            ("m²", 1, ["m2", "sq m", "sq meter", "sqm"]), ("km²", 1e6, ["km2", "sq km", "sq kilometer"]), ("cm²", 1e-4, ["cm2", "sq cm", "sq centimeter"]),
            ("sq ft", 0.09290304, ["ft2", "sqft", "sq feet", "sq foot"]), ("sq in", 0.00064516, ["in2", "sq inch", "sq inches"]),
            ("sq yd", 0.83612736, ["yd2", "sq yard"]), ("sq mi", 2_589_988.110336, ["mi2", "sq mile"]),
            ("ha", 10_000, ["hectare"]), ("acres", 4046.8564224, ["acre", "ac"])
        ])
        all += list(.speed, [
            ("m/s", 1, ["mps", "meters/second", "meter/second"]), ("km/h", 1 / 3.6, ["kmh", "kph", "kmph", "kilometers/hour"]),
            ("mph", 0.44704, ["mi/h", "miles/hour"]), ("ft/s", 0.3048, ["fps", "feet/second"]), ("knots", 1852.0 / 3600, ["knot", "kn", "kt", "kts"])
        ])
        all += list(.time, [
            ("s", 1, ["sec", "secs", "second"]), ("ms", 0.001, ["msec", "millisecond"]), ("µs", 1e-6, ["us", "microsecond"]), ("min", 60, ["mins", "minute"]),
            ("h", 3600, ["hr", "hrs", "hour"]), ("days", 86400, ["d", "day"]), ("weeks", 604_800, ["wk", "wks", "week"]), ("years", 31_536_000, ["yr", "yrs", "year"])
        ])
        all += list(.data, [("bytes", 1, ["B", "byte"])] + bytes.map { ($0.0 + "B", $0.1, [$0.2 + "byte"]) } + binary.map { ($0.0 + "B", $0.1, [$0.2 + "byte"]) }
            + [("bits", 0.125, ["bit"])] + bytes.map { ($0.0 + "b", $0.1 / 8, [$0.2 + "bit"]) })
        // "mbps" is what internet providers sell: bits.
        all += list(.dataRate, bytes.prefix(4).map { ($0.0 + "bps", $0.1, [$0.0 + "b/s", $0.2 + "bits/second"]) }
            + bytes.prefix(4).map { ($0.0 + "B/s", $0.1 * 8, [$0.0 + "Bps", $0.2 + "bytes/second"]) })
        all += list(.energy, [
            ("J", 1, ["joule"]), ("kJ", 1000, ["kilojoule"]), ("kcal", 4184, ["cal", "calorie", "kilocalorie"]),
            ("Wh", 3600, ["watt hour"]), ("kWh", 3_600_000, ["kilowatt hour"]), ("BTU", 1055.05585262, [])
        ])
        all += list(.power, [("W", 1, ["watt"]), ("kW", 1000, ["kilowatt"]), ("hp", 745.69987158227022, ["horsepower"])])
        all += list(.pressure, [
            ("Pa", 1, ["pascal"]), ("hPa", 100, ["mbar", "millibar"]), ("kPa", 1000, ["kilopascal"]), ("bar", 100_000, []),
            ("psi", 6894.757293168, []), ("atm", 101_325, ["atmosphere"]), ("mmHg", 133.322387415, [])
        ])
        all += list(.angle, [("degrees", 1, ["deg", "degree"]), ("rad", 180 / .pi, ["radian"])])
        all += [
            (Unit(dimension: .fuel, symbol: "L/100 km", factor: 1), ["l/100km", "l/100 km"]),
            (Unit(dimension: .fuel, symbol: "mpg", factor: 235.214583333333, isInverse: true), ["us mpg", "miles/gallon"]),
            (Unit(dimension: .fuel, symbol: "UK mpg", factor: 282.480936331822, isInverse: true), ["imperial mpg"]),
            (Unit(dimension: .fuel, symbol: "km/L", factor: 100, isInverse: true), ["kpl"])
        ]
        return all
    }()

    static var all: [Unit] { table.map(\.0) }

    private static let exact: [String: Unit] = {
        var found: [String: Unit] = [:]
        for (unit, names) in table { for name in [unit.symbol] + names where found[name] == nil { found[name] = unit } }
        return found
    }()

    private static let named: [String: Unit] = {
        var found: [String: Unit] = [:]
        for (unit, names) in table {
            for name in [unit.symbol] + names {
                let name = name.lowercased()
                for spelling in name.count > 2 ? [name, name + "s"] : [name] where found[spelling] == nil { found[spelling] = unit }
            }
        }
        return found
    }()

    /// What a unit is usually converted to.
    private static let usual: [String: String] = [
        "m": "ft", "km": "mi", "cm": "in", "mm": "in", "mi": "km", "yd": "m", "ft": "m", "in": "cm", "nmi": "km",
        "kg": "lb", "g": "oz", "lb": "kg", "oz": "g", "st": "kg", "t": "lb", "US ton": "t",
        "°C": "f", "°F": "c", "K": "c",
        "L": "gal", "mL": "fl oz", "US gal": "l", "UK gal": "l", "US qt": "l", "US pt": "ml", "UK pt": "ml", "US cups": "ml", "US fl oz": "ml", "tbsp": "ml", "tsp": "ml",
        "m²": "sq ft", "sq ft": "m2", "km²": "sq mi", "sq mi": "km2", "ha": "acres", "acres": "ha", "sq in": "cm2", "cm²": "sq in", "sq yd": "m2",
        "km/h": "mph", "mph": "km/h", "m/s": "km/h", "ft/s": "m/s", "knots": "km/h",
        "kJ": "kcal", "kcal": "kJ", "BTU": "kJ", "hp": "kW", "kW": "hp", "psi": "bar", "bar": "psi", "kPa": "psi", "atm": "psi",
        "L/100 km": "mpg", "mpg": "l/100km", "UK mpg": "l/100km", "km/L": "mpg"
    ]
}
