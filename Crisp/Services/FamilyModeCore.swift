import CommonCrypto
import CryptoKit
import Foundation
import Security

/// Pure-Foundation core logic for Family & Kid Mode (`family-dns`).
/// Handles salted SHA-256 parent PIN hashing, offline Apple `.mobileconfig`
/// encrypted DNS profile generation, session timer math, and volume clamping.
enum FamilyModeCore {
    enum DNSPreset: String, CaseIterable, Identifiable, Codable, Sendable {
        case cloudflareFamily = "cloudflare-family"
        case ciraFamily = "cira-family"
        case nextDNS = "nextdns"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .cloudflareFamily: "Cloudflare Family"
            case .ciraFamily: "Canadian Shield Family"
            case .nextDNS: "NextDNS (Custom ID)"
            }
        }

        var subtitle: String {
            switch self {
            case .cloudflareFamily: String(localized: "Blocks malware and adult content")
            case .ciraFamily: String(localized: "Canadian. Blocks malware and adult content.")
            case .nextDNS: String(localized: "Uses your own block list and schedules")
            }
        }

        var ipv4: [String] {
            switch self {
            case .cloudflareFamily: ["1.1.1.3", "1.0.0.3"]
            case .ciraFamily: ["149.112.121.30", "149.112.122.30"]
            case .nextDNS: ["45.90.28.0", "45.90.30.0"]
            }
        }

        func dohURL(nextDNSID: String = "") -> String? {
            switch self {
            case .cloudflareFamily:
                return "https://family.cloudflare-dns.com/dns-query"
            case .ciraFamily:
                return "https://family.canadianshield.cira.ca/dns-query"
            case .nextDNS:
                guard let clean = sanitizedNextDNSID(nextDNSID) else { return nil }
                return "https://dns.nextdns.io/\(clean)"
            }
        }
    }

    enum ExpiryAction: String, CaseIterable, Identifiable, Codable, Sendable {
        case lockScreen
        case logOut

        var id: String { rawValue }

        var title: String {
            switch self {
            case .lockScreen: String(localized: "Lock Screen (Safe)")
            case .logOut: String(localized: "Log Out User")
            }
        }
    }

    enum MobileConfigError: Error, Equatable, Sendable {
        case invalidNextDNSID
        case serializationFailed
    }

    /// Validates and normalizes a NextDNS profile ID (ASCII alphanumeric, 3–12 chars).
    static func sanitizedNextDNSID(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard (3...12).contains(trimmed.count),
              trimmed.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 122) }) else {
            return nil
        }
        return trimmed
    }

    /// Clamps an output volume level (`0.0...1.0`) to a ceiling (`0.2...1.0`).
    static func clampVolume(_ volume: Float, ceiling: Float) -> Float {
        let safeCeiling = min(max(ceiling, 0.2), 1.0)
        return min(max(volume, 0.0), safeCeiling)
    }

    /// Formats remaining session seconds as `MM:SS` or `H:MM:SS`.
    static func formatRemaining(_ seconds: Int) -> String {
        let clamped = max(seconds, 0)
        let hours = clamped / 3600
        let mins = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    /// Returns a warning message when crossing the 5-minute or 1-minute mark.
    static func warningMilestone(previousSeconds: Int, currentSeconds: Int) -> String? {
        if previousSeconds > 300 && currentSeconds <= 300 && currentSeconds > 60 {
            return String(localized: "5 minutes left in this session.")
        }
        if previousSeconds > 60 && currentSeconds <= 60 && currentSeconds > 0 {
            return String(localized: "1 minute left. Save your work.")
        }
        return nil
    }

    /// Seconds to wait after another five wrong PINs: 30 at first, at most 15 minutes.
    static func pinWait(lockouts: Int) -> Double { min(30 * pow(2, Double(max(lockouts, 0))), 900) }

    private static let pbkdf2Rounds: UInt32 = 100_000

    /// Generates a salted PBKDF2-HMAC-SHA256 hash stored as `<saltHex>:<digestHex>`.
    static func hashPIN(_ pin: String, salt: Data? = nil) -> String? {
        let trimmed = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return nil }

        let saltData: Data
        if let salt {
            guard !salt.isEmpty else { return nil }
            saltData = salt
        } else {
            var bytes = [UInt8](repeating: 0, count: 32)
            let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
            guard status == errSecSuccess else { return nil }
            saltData = Data(bytes)
        }

        guard let digest = computeDigest(pin: trimmed, salt: saltData) else { return nil }
        return "\(saltData.hexString):\(digest.hexString)"
    }

    /// Constant-time verification of a PIN against a `<saltHex>:<digestHex>` record.
    static func verifyPIN(_ pin: String, against stored: String) -> Bool {
        let parts = stored.split(separator: ":")
        guard parts.count == 2,
              let salt = Data(hexString: String(parts[0])),
              let expected = Data(hexString: String(parts[1])) else {
            return false
        }
        let trimmed = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let actual = computeDigest(pin: trimmed, salt: salt) else {
            return false
        }
        return constantTimeEqual(actual, expected)
    }

    /// Builds an Apple `.mobileconfig` XML plist for encrypted DNS (`com.apple.dnsSettings.managed`).
    /// Setting `disallowRemoval = true` prevents Standard (non-admin) accounts from removing it.
    static func generateMobileConfig(
        preset: DNSPreset,
        nextDNSID: String = "",
        disallowRemoval: Bool = true
    ) throws -> Data {
        guard let serverURL = preset.dohURL(nextDNSID: nextDNSID) else {
            throw MobileConfigError.invalidNextDNSID
        }

        let dnsSettings: [String: Any] = [
            "DNSProtocol": "HTTPS",
            "ServerURL": serverURL,
            "ServerAddresses": preset.ipv4,
        ]

        let dnsPayload: [String: Any] = [
            "PayloadType": "com.apple.dnsSettings.managed",
            "PayloadVersion": 1,
            "PayloadIdentifier": "ca.navaja.family.dns.\(preset.rawValue)",
            "PayloadUUID": UUID().uuidString.uppercased(),
            "PayloadDisplayName": "\(preset.title) (Navaja Family DNS)",
            "PayloadDescription": preset.subtitle,
            "DNSSettings": dnsSettings,
        ]

        let profile: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": "ca.navaja.family.profile.\(preset.rawValue)",
            "PayloadUUID": UUID().uuidString.uppercased(),
            "PayloadDisplayName": "Navaja Family DNS: \(preset.title)",
            "PayloadDescription": "Blocks unsafe sites. Install it once from an administrator account. Standard accounts cannot remove it.",
            "PayloadOrganization": "Navaja (Local Profile)",
            "PayloadRemovalDisallowed": disallowRemoval,
            "PayloadScope": "System",
            "PayloadContent": [dnsPayload],
        ]

        do {
            return try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0)
        } catch {
            throw MobileConfigError.serializationFailed
        }
    }

    private static func computeDigest(pin: String, salt: Data) -> Data? {
        let passwordData = Data(pin.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = passwordData.withUnsafeBytes { passwordBytes in
            salt.withUnsafeBytes { saltBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBytes.baseAddress?.assumingMemoryBound(to: Int8.self),
                    passwordData.count,
                    saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self),
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    pbkdf2Rounds,
                    &derived,
                    derived.count
                )
            }
        }
        return status == kCCSuccess ? Data(derived) : nil
    }

    private static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(lhs, rhs) {
            diff |= a ^ b
        }
        return diff == 0
    }
}

private extension Data {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }

    init?(hexString: String) {
        let chars = Array(hexString)
        guard chars.count % 2 == 0, !chars.isEmpty else { return nil }
        var data = Data(capacity: chars.count / 2)
        var i = 0
        while i < chars.count {
            let pair = String(chars[i...(i + 1)])
            guard let byte = UInt8(pair, radix: 16) else { return nil }
            data.append(byte)
            i += 2
        }
        self = data
    }
}
