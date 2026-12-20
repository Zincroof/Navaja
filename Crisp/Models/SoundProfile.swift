import Foundation

struct SoundBand: Codable, Equatable {
    enum Kind: String, Codable { case peak = "P", lowShelf = "L", highShelf = "H" }
    var kind: Kind
    var frequency: Double
    var gain: Double
    var q: Double
}

/// An equaliser setting: bands, and how far all is turned down first so that they cannot clip.
struct SoundProfile: Codable, Equatable {
    var preamp = 0.0
    var bands: [SoundBand] = []

    static let mostBands = 32
    static let graphicFrequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    static func graphic(_ gains: [Double]) -> SoundProfile {
        SoundProfile(preamp: -max(0, gains.max() ?? 0), bands: zip(graphicFrequencies, gains).compactMap { frequency, gain in
            abs(gain) < 0.05 ? nil : SoundBand(kind: .peak, frequency: frequency, gain: gain, q: 1.41)
        })
    }

    /// AutoEq's and Equalizer APO's text format. nil if there is no filter in it.
    init?(text: String) {
        for line in text.split(whereSeparator: \.isNewline) {
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            func number(after word: String) -> Double? {
                words.firstIndex { $0.caseInsensitiveCompare(word) == .orderedSame }
                    .flatMap { words.indices.contains($0 + 1) ? Double(words[$0 + 1]) : nil }
            }
            if let value = number(after: "Preamp:") { preamp = min(0, value) }
            guard words.first?.lowercased().hasPrefix("filter") == true, words.contains("ON"),
                  let frequency = number(after: "Fc"), let gain = number(after: "Gain") else { continue }
            let kind: SoundBand.Kind? = words.contains("PK") ? .peak : words.contains { $0.hasPrefix("LS") } ? .lowShelf
                : words.contains { $0.hasPrefix("HS") } ? .highShelf : nil
            guard let kind, (10...24000).contains(frequency), abs(gain) <= 40, bands.count < Self.mostBands else { continue }
            bands.append(SoundBand(kind: kind, frequency: frequency, gain: gain, q: max(0.05, number(after: "Q") ?? 0.7)))
        }
        if bands.isEmpty { return nil }
    }

    /// As packed by scripts/headphone-profiles.py.
    init?(packed: Substring) {
        let parts = packed.split(separator: ";")
        guard let first = parts.first, let preamp = Double(first) else { return nil }
        self.preamp = preamp
        bands = parts.dropFirst().prefix(Self.mostBands).compactMap { part in
            let words = part.split(separator: " ")
            guard words.count == 4, let kind = SoundBand.Kind(rawValue: String(words[0])), let frequency = Double(words[1]),
                  let gain = Double(words[2]), let q = Double(words[3]) else { return nil }
            return SoundBand(kind: kind, frequency: frequency, gain: gain, q: q)
        }
    }

    init(preamp: Double = 0, bands: [SoundBand] = []) {
        self.preamp = preamp
        self.bands = bands
    }

    /// Decibels at a frequency, for the curve.
    func response(at frequency: Double, rate: Double = 48000) -> Double {
        bands.reduce(preamp) { $0 + Biquad($1, rate: rate).decibels(at: frequency, rate: rate) }
    }
}

/// One band as a filter (Robert Bristow-Johnson's equaliser formulas).
struct Biquad: Equatable {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

    init() {}

    init(_ band: SoundBand, rate: Double) {
        guard band.frequency < rate * 0.49 else { return }  // past what the device can play
        let a = pow(10, band.gain / 40), w = 2 * Double.pi * band.frequency / rate
        let cosine = cos(w), alpha = sin(w) / (2 * band.q), root = 2 * sqrt(a) * alpha
        let a0: Double
        switch band.kind {
        case .peak:
            a0 = 1 + alpha / a
            (b0, b1, b2) = (1 + alpha * a, -2 * cosine, 1 - alpha * a)
            (a1, a2) = (-2 * cosine, 1 - alpha / a)
        case .lowShelf:
            a0 = (a + 1) + (a - 1) * cosine + root
            (b0, b1, b2) = (a * ((a + 1) - (a - 1) * cosine + root), 2 * a * ((a - 1) - (a + 1) * cosine),
                            a * ((a + 1) - (a - 1) * cosine - root))
            (a1, a2) = (-2 * ((a - 1) + (a + 1) * cosine), (a + 1) + (a - 1) * cosine - root)
        case .highShelf:
            a0 = (a + 1) - (a - 1) * cosine + root
            (b0, b1, b2) = (a * ((a + 1) + (a - 1) * cosine + root), -2 * a * ((a - 1) + (a + 1) * cosine),
                            a * ((a + 1) + (a - 1) * cosine - root))
            (a1, a2) = (2 * ((a - 1) - (a + 1) * cosine), (a + 1) - (a - 1) * cosine - root)
        }
        b0 /= a0; b1 /= a0; b2 /= a0; a1 /= a0; a2 /= a0
    }

    func decibels(at frequency: Double, rate: Double) -> Double {
        let w = 2 * Double.pi * frequency / rate
        func power(_ c0: Double, _ c1: Double, _ c2: Double) -> Double {
            let real = c0 + c1 * cos(w) + c2 * cos(2 * w), imaginary = c1 * sin(w) + c2 * sin(2 * w)
            return real * real + imaginary * imaginary
        }
        return 10 * log10(power(b0, b1, b2) / power(1, a1, a2))
    }
}

/// Finds the profile of the headphones a device's name stands for.
enum HeadphoneMatch {
    static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// "WH-1000XM4" is AutoEq's "Sony WH-1000XM4", and "Ana's AirPods Pro" its "Apple AirPods Pro".
    static func best(for device: String, in names: some Sequence<String>) -> String? {
        let device = words(device)
        var best: (name: String, score: Int)?
        for name in names {
            // "(ANC on)" and the like are the same headphones in another state.
            let plain = name.prefix { $0 != "(" }
            let model = words(String(plain))
            let matched: Int
            if contains(model, device), isModel(device) {
                matched = device.joined().count * 10 - (model.count - device.count) * 3
            } else if model.count > 1, contains(device, Array(model.dropFirst())), isModel(Array(model.dropFirst())) {
                matched = model.dropFirst().joined().count * 10
            } else {
                continue
            }
            let score = matched * 10 + (plain.count == name.count ? 5 : name.localizedCaseInsensitiveContains("ANC on") ? 3 : 0)
            if score > best?.score ?? 0 { best = (name, score) }
        }
        return best?.name
    }

    /// Enough of a name to mean one model: not "Headphones", "Boom 2" or a brand.
    private static func isModel(_ words: [String]) -> Bool {
        let text = words.joined()
        let generic: Set = ["headphones", "headphone", "headset", "speakers", "speaker", "earbuds", "bluetooth", "external", "usb", "audio"]
        if text == "earpods" { return true }  // a whole model name without a number
        guard text.count >= 4, !words.allSatisfy(generic.contains) else { return false }
        return words.count > 1 ? text.count >= 7 : text.contains(where: \.isNumber) && text.contains(where: \.isLetter)
    }

    private static func contains(_ all: [String], _ part: [String]) -> Bool {
        guard !part.isEmpty, part.count <= all.count else { return false }
        return (0...(all.count - part.count)).contains { Array(all[$0..<($0 + part.count)]) == part }
    }
}

/// Volume settings as the sliders show them: 1 is untouched.
enum SoundGain {
    /// Below 1 as the ear hears it, above it plain multiplication.
    static func factor(_ level: Double) -> Float { Float(level <= 1 ? max(0, level) * max(0, level) : level) }

    /// Leaves quiet sound alone and rounds off what would clip.
    static func limited(_ sample: Float) -> Float {
        let knee: Float = 0.8, size = abs(sample)
        guard size > knee else { return sample }
        let rounded = knee + (1 - knee) * tanh((size - knee) / (1 - knee))
        return sample < 0 ? -rounded : rounded
    }
}

/// One scale for the keys and the slider: the Mac's own volume, then the boost, drawn in red.
enum VolumeScale {
    /// Where the Mac's own loudest sits on the slider, at the end of the twelfth of its 16 parts.
    static let systemEnd = 0.75
    /// The keys stop at 200%; the Sound page goes further.
    static let keysEnd = 2.0

    /// `level` is the Mac's volume, 0...100. The result is 0...1.
    static func position(level: Double, boost: Double) -> Double {
        guard level >= 99.5, boost > 1 else { return min(max(level, 0), 100) / 100 * systemEnd }
        return systemEnd + (min(boost, keysEnd) - 1) / (keysEnd - 1) * (1 - systemEnd)
    }

    static func split(_ position: Double) -> (level: Double, boost: Double) {
        if position < systemEnd - 0.015 { return (max(0, position) / systemEnd * 100, 1) }
        if position < systemEnd + 0.015 { return (100, 1) }  // easy to find again
        return (100, 1 + (min(position, 1) - systemEnd) / (1 - systemEnd) * (keysEnd - 1))
    }

    /// A key press: up fills the Mac's own volume before the boost, and down empties the boost first.
    static func step(level: Double, boost: Double, up: Bool, fine: Bool) -> (level: Double, boost: Double) {
        guard level >= 99.5, up || boost > 1 else {
            // Turned down elsewhere while boosted, the Mac would stay twice as loud at every
            // level, with nothing red to show for it. Down ends that.
            return (min(max(BrightnessKeySteps.next(from: level, up: up, fine: fine), 0), 100), up ? boost : 1)
        }
        let part = fine ? 0.0625 : 0.25, parts = (boost - 1) / part
        let next = up ? (parts + 0.001).rounded(.down) + 1 : (parts - 0.001).rounded(.up) - 1
        return (100, up ? max(boost, min(1 + next * part, keysEnd)) : max(1, 1 + next * part))
    }
}
