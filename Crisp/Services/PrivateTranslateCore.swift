import Foundation
import NaturalLanguage

/// Pure offline language metadata, detection, and validation for Private Translate.
/// Zero network calls, zero disk persistence.
enum PrivateTranslateCore {
    struct LanguageOption: Identifiable, Hashable, Sendable {
        let code: String
        let name: String
        var id: String { code }
    }

    struct HistoryItem: Identifiable, Equatable, Sendable {
        let id: UUID
        let sourceText: String
        let translatedText: String
        let sourceCode: String
        let targetCode: String
        let timestamp: Date

        init(
            id: UUID = UUID(),
            sourceText: String,
            translatedText: String,
            sourceCode: String,
            targetCode: String,
            timestamp: Date = Date()
        ) {
            self.id = id
            self.sourceText = sourceText
            self.translatedText = translatedText
            self.sourceCode = sourceCode
            self.targetCode = targetCode
            self.timestamp = timestamp
        }
    }

    static let autoCode = "auto"
    static let maxCharacters = 5_000
    static let maxHistoryItems = 20

    static let supportedLanguages: [LanguageOption] = [
        .init(code: "en", name: String(localized: "English")),
        .init(code: "es", name: String(localized: "Spanish")),
        .init(code: "fr", name: String(localized: "French")),
        .init(code: "de", name: String(localized: "German")),
        .init(code: "it", name: String(localized: "Italian")),
        .init(code: "pt", name: String(localized: "Portuguese")),
        .init(code: "ja", name: String(localized: "Japanese")),
        .init(code: "ko", name: String(localized: "Korean")),
        .init(code: "zh-Hans", name: String(localized: "Chinese (Simplified)")),
        .init(code: "zh-Hant", name: String(localized: "Chinese (Traditional)")),
        .init(code: "nl", name: String(localized: "Dutch")),
        .init(code: "pl", name: String(localized: "Polish")),
        .init(code: "ru", name: String(localized: "Russian")),
        .init(code: "uk", name: String(localized: "Ukrainian")),
        .init(code: "ar", name: String(localized: "Arabic")),
        .init(code: "tr", name: String(localized: "Turkish")),
        .init(code: "vi", name: String(localized: "Vietnamese")),
        .init(code: "id", name: String(localized: "Indonesian")),
        .init(code: "hi", name: String(localized: "Hindi")),
        .init(code: "th", name: String(localized: "Thai"))
    ]

    static let supportedCodes: Set<String> = Set(supportedLanguages.map(\.code))

    static func displayName(for code: String) -> String {
        if code == autoCode { return String(localized: "Auto-detect") }
        return supportedLanguages.first(where: { $0.code == code })?.name ?? code
    }

    static func canTranslate(text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= maxCharacters
    }

    /// Detects the dominant language locally using NaturalLanguage (no network).
    /// Returns a supported BCP-47 code when confident enough.
    static func detectLanguage(for text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        guard let dominant = recognizer.dominantLanguage else { return nil }
        let raw = dominant.rawValue
        if supportedCodes.contains(raw) { return raw }
        if raw == "zh" { return "zh-Hans" }
        let base = raw.split(separator: "-").first.map(String.init) ?? raw
        return supportedCodes.contains(base) ? base : nil
    }

    /// Resolves source/target codes so "auto" maps to a concrete language and avoids same-to-same.
    static func resolveLanguages(source: String, target: String, sample: String) -> (source: String, target: String) {
        let safeTarget = supportedCodes.contains(target) ? target : "es"
        let resolvedSource: String
        if source == autoCode {
            resolvedSource = detectLanguage(for: sample) ?? (safeTarget == "en" ? "es" : "en")
        } else {
            resolvedSource = supportedCodes.contains(source) ? source : "en"
        }
        if resolvedSource == safeTarget {
            let fallbackTarget = resolvedSource == "en" ? "es" : "en"
            return (resolvedSource, fallbackTarget)
        }
        return (resolvedSource, safeTarget)
    }

    /// Swaps source and target cleanly even when source is set to "auto".
    static func swapCodes(source: String, target: String, detected: String?) -> (source: String, target: String) {
        let newSource = supportedCodes.contains(target) ? target : "es"
        let resolvedOldSource = source == autoCode ? (detected ?? (target == "en" ? "es" : "en")) : source
        let newTarget = resolvedOldSource == newSource ? (newSource == "en" ? "es" : "en") : resolvedOldSource
        return (newSource, newTarget)
    }

    static func appendHistory(_ item: HistoryItem, to history: [HistoryItem]) -> [HistoryItem] {
        var next = [item] + history.filter {
            !($0.sourceText == item.sourceText && $0.sourceCode == item.sourceCode && $0.targetCode == item.targetCode)
        }
        if next.count > maxHistoryItems {
            next.removeLast(next.count - maxHistoryItems)
        }
        return next
    }
}
