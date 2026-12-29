import Foundation

/// Pure request-building, URL validation, response parsing, and history models for Screenshot Share Links.
/// Zero network or AppKit dependency so all edge cases are unit-testable.
enum ScreenshotShareProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case tempExpiring = "Expiring Link (Litterbox)"
    case customHTTPS = "Custom HTTPS Endpoint"

    var id: String { rawValue }
}

enum ScreenshotShareExpiry: String, Codable, CaseIterable, Identifiable, Sendable {
    case oneHour = "1h"
    case twelveHours = "12h"
    case oneDay = "24h"
    case threeDays = "72h"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .oneHour: return "1 hour"
        case .twelveHours: return "12 hours"
        case .oneDay: return "24 hours"
        case .threeDays: return "72 hours"
        }
    }

    var seconds: TimeInterval {
        switch self {
        case .oneHour: return 3_600
        case .twelveHours: return 43_200
        case .oneDay: return 86_400
        case .threeDays: return 259_200
        }
    }
}

struct ScreenshotShareConfig: Codable, Equatable, Sendable {
    var isEnabled: Bool = false
    var provider: ScreenshotShareProvider = .customHTTPS
    var expiry: ScreenshotShareExpiry = .oneDay
    var customEndpointURL: String = ""
    var customFormField: String = "file"
    var customResponseKeyPath: String = "url"
    var copyLinkAutomatically: Bool = true
}

struct SharedLinkRecord: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    let url: String
    let filename: String
    let provider: ScreenshotShareProvider
    let createdAt: Date
    let expiresAt: Date?

    func isExpired(at date: Date = Date()) -> Bool {
        guard let expiresAt else { return false }
        return date >= expiresAt
    }
}

enum ScreenshotShareCore {
    static let litterboxEndpoint = URL(string: "https://litterbox.catbox.moe/resources/internals/api.php")!

    /// Validates an upload endpoint URL. Enforces `https://` except for explicit loopback (`localhost` / `127.0.0.1`).
    static func validateEndpointURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }
        if scheme == "https" {
            return components.url
        }
        if scheme == "http" && (host == "localhost" || host == "127.0.0.1") {
            return components.url
        }
        return nil
    }

    static func sanitizedFilename(_ raw: String) -> String {
        let forbidden: Set<UnicodeScalar> = ["\"", "\r", "\n", "\\", "/"]
        let filtered = String(String.UnicodeScalarView(raw.unicodeScalars.filter { !forbidden.contains($0) }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return filtered.isEmpty ? "screenshot.png" : filtered
    }

    static func buildMultipartBody(
        boundary: String,
        fields: [(name: String, value: String)],
        fileField: String,
        filename: String,
        mimeType: String,
        fileData: Data
    ) -> Data {
        var body = Data()
        let safeField = fileField.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "file" : fileField
        let safeName = sanitizedFilename(filename)

        for field in fields {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(sanitizedFilename(field.name))\"\r\n\r\n".utf8))
            body.append(Data("\(field.value)\r\n".utf8))
        }

        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(sanitizedFilename(safeField))\"; filename=\"\(safeName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return body
    }

    /// Extracts a shareable `http(s)://` URL from either a plain-text body or a JSON object via dot key path.
    static func extractLink(from data: Data, jsonKeyPath: String = "url") -> String? {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let path = jsonKeyPath.trimmingCharacters(in: .whitespacesAndNewlines)
            if !path.isEmpty, let found = lookupKeyPath(path, in: json), isValidShareURL(found) {
                return found
            }
            for fallback in ["url", "link", "data.url", "data.link"] {
                if let found = lookupKeyPath(fallback, in: json), isValidShareURL(found) {
                    return found
                }
            }
            return nil
        }

        if let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           isValidShareURL(text) {
            return text
        }
        return nil
    }

    static func isValidShareURL(_ raw: String) -> Bool {
        guard let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              let host = components.host, !host.isEmpty else {
            return false
        }
        return true
    }

    private static func lookupKeyPath(_ keyPath: String, in root: [String: Any]) -> String? {
        let parts = keyPath.split(separator: ".").map(String.init)
        var current: Any = root
        for part in parts {
            guard let dict = current as? [String: Any], let next = dict[part] else { return nil }
            current = next
        }
        return (current as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func statusSummary(config: ScreenshotShareConfig, historyCount: Int) -> String {
        guard config.isEnabled else { return "Off · uploads only when you click Share Link" }
        let target = config.provider == .tempExpiring ? "Expiring (\(config.expiry.rawValue))" : "Custom HTTPS"
        return "\(target) · \(historyCount) shared"
    }
}
