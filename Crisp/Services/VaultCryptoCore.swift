import CryptoKit
import Foundation
import Security

/// Pure cryptographic, TOTP (RFC 6238), and vault serialization primitives.
/// 100% offline, zero cloud, zero AppKit dependency so every path is unit-testable.
enum VaultCryptoError: Error, LocalizedError, Equatable {
    case invalidBase32
    case invalidOTPAuthURI(String)
    case randomGenerationFailed
    case keyDerivationFailed
    case encryptionFailed
    case decryptionFailed
    case unsupportedVaultVersion(Int)
    case weakKDFParameters
    case emptyCharacterSet

    var errorDescription: String? {
        switch self {
        case .invalidBase32: return "Invalid Base32 secret key."
        case .invalidOTPAuthURI(let reason): return "Invalid otpauth URI: \(reason)"
        case .randomGenerationFailed: return "System random generator failed."
        case .keyDerivationFailed: return "Key derivation failed."
        case .encryptionFailed: return "Encryption failed."
        case .decryptionFailed: return "Wrong passphrase or corrupted vault."
        case .unsupportedVaultVersion(let v): return "Unsupported vault format version \(v)."
        case .weakKDFParameters: return "Vault key derivation parameters are below minimum safety thresholds."
        case .emptyCharacterSet: return "Select at least one character type."
        }
    }
}

// MARK: - RFC 4648 Base32

enum Base32 {
    private static let alphabet: [UInt8: UInt8] = {
        var map: [UInt8: UInt8] = [:]
        for (i, ch) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8.enumerated() {
            map[ch] = UInt8(i)
        }
        return map
    }()

    /// Decodes an RFC 4648 Base32 string (case-insensitive, ignoring spaces and hyphens).
    static func decode(_ input: String) throws -> Data {
        let stripped = input
            .uppercased()
            .filter { $0 != " " && $0 != "-" && $0 != "\t" && $0 != "\n" && $0 != "\r" }
        guard !stripped.isEmpty else { throw VaultCryptoError.invalidBase32 }

        let cleaned: String
        if stripped.contains("=") {
            // If padded, length must be a multiple of 8 and '=' may only appear as trailing padding.
            guard stripped.count % 8 == 0 else { throw VaultCryptoError.invalidBase32 }
            let trimmed = stripped.trimmingCharacters(in: CharacterSet(charactersIn: "="))
            guard !trimmed.contains("=") else { throw VaultCryptoError.invalidBase32 }
            cleaned = trimmed
        } else {
            cleaned = stripped
        }

        // RFC 4648 valid unpadded lengths mod 8 are 0, 2, 4, 5, 7 (1, 3, 6 cannot form whole bytes).
        let rem = cleaned.count % 8
        guard !cleaned.isEmpty, rem != 1, rem != 3, rem != 6 else {
            throw VaultCryptoError.invalidBase32
        }

        var output = Data()
        output.reserveCapacity((cleaned.count * 5) / 8)
        var buffer: UInt32 = 0
        var bitsLeft = 0

        for byte in cleaned.utf8 {
            guard let val = alphabet[byte] else {
                throw VaultCryptoError.invalidBase32
            }
            buffer = (buffer << 5) | UInt32(val)
            bitsLeft += 5
            if bitsLeft >= 8 {
                bitsLeft -= 8
                output.append(UInt8((buffer >> bitsLeft) & 0xFF))
            }
        }
        if bitsLeft > 0 {
            let mask: UInt32 = (1 << bitsLeft) - 1
            guard (buffer & mask) == 0 else {
                throw VaultCryptoError.invalidBase32
            }
        }
        guard !output.isEmpty else { throw VaultCryptoError.invalidBase32 }
        return output
    }
}

// MARK: - RFC 6238 TOTP

enum TOTPAlgorithm: String, Codable, CaseIterable, Sendable {
    case sha1 = "SHA1"
    case sha256 = "SHA256"
    case sha512 = "SHA512"
}

struct TOTPAccount: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var issuer: String
    var account: String
    var secretBase32: String
    var digits: Int = 6
    var period: Int = 30
    var algorithm: TOTPAlgorithm = .sha1
    var addedAt: Date = Date()

    var displayTitle: String {
        if !issuer.isEmpty && !account.isEmpty { return "\(issuer) (\(account))" }
        if !issuer.isEmpty { return issuer }
        return account.isEmpty ? "2FA Account" : account
    }
}

enum TOTPGenerator {
    static func code(
        secret: Data,
        date: Date = Date(),
        period: Int = 30,
        digits: Int = 6,
        algorithm: TOTPAlgorithm = .sha1
    ) -> String {
        let safePeriod = max(1, period)
        let safeDigits = min(max(digits, 6), 8)
        let seconds = max(0, Int64(floor(date.timeIntervalSince1970)))
        let counter = UInt64(seconds / Int64(safePeriod))
        return hotp(secret: secret, counter: counter, digits: safeDigits, algorithm: algorithm)
    }

    static func code(for account: TOTPAccount, at date: Date = Date()) throws -> String {
        let secret = try Base32.decode(account.secretBase32)
        return code(
            secret: secret,
            date: date,
            period: account.period,
            digits: account.digits,
            algorithm: account.algorithm
        )
    }

    static func hotp(
        secret: Data,
        counter: UInt64,
        digits: Int = 6,
        algorithm: TOTPAlgorithm = .sha1
    ) -> String {
        var bigEndianCounter = counter.bigEndian
        let counterData = withUnsafeBytes(of: &bigEndianCounter) { Data($0) }
        let key = SymmetricKey(data: secret)

        let hashBytes: [UInt8]
        switch algorithm {
        case .sha1:
            let mac = HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: key)
            hashBytes = Array(mac)
        case .sha256:
            let mac = HMAC<SHA256>.authenticationCode(for: counterData, using: key)
            hashBytes = Array(mac)
        case .sha512:
            let mac = HMAC<SHA512>.authenticationCode(for: counterData, using: key)
            hashBytes = Array(mac)
        }

        let offset = Int(hashBytes[hashBytes.count - 1] & 0x0F)
        let binary: UInt32 =
            (UInt32(hashBytes[offset] & 0x7F) << 24)
            | (UInt32(hashBytes[offset + 1]) << 16)
            | (UInt32(hashBytes[offset + 2]) << 8)
            | UInt32(hashBytes[offset + 3])

        let mod: UInt32 = switch digits {
        case 6: 1_000_000
        case 7: 10_000_000
        case 8: 100_000_000
        default: 1_000_000
        }
        let otp = binary % mod
        return String(format: "%0*u", digits, otp)
    }

    static func remainingSeconds(date: Date = Date(), period: Int = 30) -> Int {
        let safePeriod = max(1, period)
        let elapsed = Int(floor(date.timeIntervalSince1970)) % safePeriod
        let positiveElapsed = elapsed >= 0 ? elapsed : elapsed + safePeriod
        return safePeriod - positiveElapsed
    }

    static func progress(date: Date = Date(), period: Int = 30) -> Double {
        let safePeriod = Double(max(1, period))
        let rem = Double(remainingSeconds(date: date, period: period))
        return min(max(rem / safePeriod, 0), 1)
    }

    static func formatted(_ code: String) -> String {
        if code.count == 6 {
            return "\(code.prefix(3)) \(code.suffix(3))"
        } else if code.count == 8 {
            return "\(code.prefix(4)) \(code.suffix(4))"
        }
        return code
    }
}

// MARK: - otpauth:// URI Parser

enum OTPAuthURI {
    /// Parses `otpauth://totp/Issuer:account?secret=BASE32&issuer=Issuer&algorithm=SHA1&digits=6&period=30`.
    static func parse(_ raw: String) throws -> TOTPAccount {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed) else {
            throw VaultCryptoError.invalidOTPAuthURI("Malformed URL.")
        }
        guard components.scheme?.lowercased() == "otpauth" else {
            throw VaultCryptoError.invalidOTPAuthURI("Must start with otpauth://.")
        }
        guard components.host?.lowercased() == "totp" else {
            throw VaultCryptoError.invalidOTPAuthURI("Only TOTP (otpauth://totp/...) is supported.")
        }

        let query = Dictionary(
            (components.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let value = item.value else { return nil }
                return (item.name.lowercased(), value)
            },
            uniquingKeysWith: { _, last in last }
        )

        guard let secret = query["secret"], !secret.isEmpty else {
            throw VaultCryptoError.invalidOTPAuthURI("Missing secret parameter.")
        }
        // Validate Base32 immediately.
        _ = try Base32.decode(secret)

        var rawLabel = components.path
        if rawLabel.hasPrefix("/") { rawLabel.removeFirst() }
        var labelIssuer = ""
        var labelAccount = rawLabel
        if let colon = rawLabel.firstIndex(of: ":") {
            labelIssuer = String(rawLabel[..<colon]).trimmingCharacters(in: .whitespaces)
            labelAccount = String(rawLabel[rawLabel.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        let issuer = (query["issuer"]?.trimmingCharacters(in: .whitespaces)).flatMap { $0.isEmpty ? nil : $0 } ?? labelIssuer

        let digits: Int
        if let dStr = query["digits"] {
            guard let d = Int(dStr), (6...8).contains(d) else {
                throw VaultCryptoError.invalidOTPAuthURI("Digits must be 6, 7, or 8.")
            }
            digits = d
        } else {
            digits = 6
        }

        let period: Int
        if let pStr = query["period"] {
            guard let p = Int(pStr), (10...120).contains(p) else {
                throw VaultCryptoError.invalidOTPAuthURI("Period must be 10–120 seconds.")
            }
            period = p
        } else {
            period = 30
        }

        let algorithm: TOTPAlgorithm
        if let algStr = query["algorithm"]?.uppercased() {
            guard let parsed = TOTPAlgorithm(rawValue: algStr) else {
                throw VaultCryptoError.invalidOTPAuthURI("Unsupported algorithm \(algStr).")
            }
            algorithm = parsed
        } else {
            algorithm = .sha1
        }

        return TOTPAccount(
            issuer: issuer,
            account: labelAccount,
            secretBase32: secret.uppercased().filter { $0 != " " && $0 != "-" },
            digits: digits,
            period: period,
            algorithm: algorithm
        )
    }
}

// MARK: - Vault Data Models & Envelope

struct VaultLogin: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var title: String
    var username: String
    var password: String
    var url: String = ""
    var notes: String = ""
    var updatedAt: Date = Date()
}

struct VaultPayload: Codable, Equatable, Sendable {
    var logins: [VaultLogin] = []
    var totpAccounts: [TOTPAccount] = []
}

struct VaultEnvelope: Codable, Equatable, Sendable {
    static let currentVersion = 1
    static let defaultRounds: UInt32 = 600_000
    static let minimumRounds: UInt32 = 100_000
    static let maximumRounds: UInt32 = 2_000_000
    static let saltLength = 32

    var version: Int
    var salt: Data
    var rounds: UInt32
    var ciphertext: Data

    /// Authenticated header bytes bound into AES-GCM AAD so KDF parameters cannot be tampered with on disk.
    var authenticatedHeader: Data {
        var data = Data()
        var v = UInt32(version).bigEndian
        var r = rounds.bigEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &r) { data.append(contentsOf: $0) }
        data.append(salt)
        return data
    }
}

enum VaultAutoLockTimeout: Int, Codable, CaseIterable, Sendable {
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case never = 0

    var label: String {
        switch self {
        case .oneMinute: return "1 minute"
        case .fiveMinutes: return "5 minutes"
        case .fifteenMinutes: return "15 minutes"
        case .never: return "Manual only"
        }
    }
}

// MARK: - AES-256-GCM & PBKDF2-HMAC-SHA256

enum VaultCrypto {
    static func randomBytes(count: Int) throws -> Data {
        guard count > 0 else { return Data() }
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { buf -> OSStatus in
            guard let base = buf.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, base)
        }
        guard status == errSecSuccess else {
            throw VaultCryptoError.randomGenerationFailed
        }
        return bytes
    }

    /// RFC 2898 PBKDF2-HMAC-SHA256 deriving a 256-bit (32-byte) key using CryptoKit's hardware-accelerated HMAC<SHA256>.
    static func deriveKey(passphrase: String, salt: Data, rounds: UInt32 = VaultEnvelope.defaultRounds) throws -> SymmetricKey {
        guard salt.count >= 16, rounds >= VaultEnvelope.minimumRounds, rounds <= VaultEnvelope.maximumRounds else {
            throw VaultCryptoError.weakKDFParameters
        }
        let derived = pbkdf2SHA256(password: Data(passphrase.utf8), salt: salt, rounds: rounds)
        return SymmetricKey(data: derived)
    }

    /// Raw single-block (32-byte) RFC 2898 PBKDF2-HMAC-SHA256 helper (exposed internally for RFC test vectors).
    static func pbkdf2SHA256(password: Data, salt: Data, rounds: UInt32) -> Data {
        // Copying the keyed state skips the key setup each round, and nothing is allocated in the loop.
        let keyed = HMAC<SHA256>(key: SymmetricKey(data: password))
        var first = keyed
        first.update(data: salt)
        first.update(data: [0, 0, 0, 1] as [UInt8])
        var u = first.finalize()
        var result = u.withUnsafeBytes { $0.loadUnaligned(as: SIMD4<UInt64>.self) }
        var done: UInt32 = 1
        while done < rounds {
            var mac = keyed
            u.withUnsafeBytes { mac.update(data: $0) }
            u = mac.finalize()
            result ^= u.withUnsafeBytes { $0.loadUnaligned(as: SIMD4<UInt64>.self) }
            done += 1
        }
        return withUnsafeBytes(of: result) { Data($0) }
    }

    static func seal(_ plaintext: Data, using key: SymmetricKey, authenticating aad: Data = Data()) throws -> Data {
        do {
            let box = try AES.GCM.seal(plaintext, using: key, authenticating: aad)
            guard let combined = box.combined else {
                throw VaultCryptoError.encryptionFailed
            }
            return combined
        } catch {
            throw VaultCryptoError.encryptionFailed
        }
    }

    static func open(_ combined: Data, using key: SymmetricKey, authenticating aad: Data = Data()) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            throw VaultCryptoError.decryptionFailed
        }
    }

    static func encryptVault(payload: VaultPayload, key: SymmetricKey, salt: Data, rounds: UInt32 = VaultEnvelope.defaultRounds) throws -> Data {
        guard salt.count >= 16, rounds >= VaultEnvelope.minimumRounds, rounds <= VaultEnvelope.maximumRounds else {
            throw VaultCryptoError.weakKDFParameters
        }
        let plaintext = try JSONEncoder().encode(payload)
        var envelope = VaultEnvelope(version: VaultEnvelope.currentVersion, salt: salt, rounds: rounds, ciphertext: Data())
        envelope.ciphertext = try seal(plaintext, using: key, authenticating: envelope.authenticatedHeader)
        return try JSONEncoder().encode(envelope)
    }

    static func decodeEnvelope(_ data: Data) throws -> VaultEnvelope {
        let envelope: VaultEnvelope
        do {
            envelope = try JSONDecoder().decode(VaultEnvelope.self, from: data)
        } catch {
            throw VaultCryptoError.decryptionFailed
        }
        guard envelope.version == VaultEnvelope.currentVersion else {
            throw VaultCryptoError.unsupportedVaultVersion(envelope.version)
        }
        guard envelope.salt.count >= 16, envelope.rounds >= VaultEnvelope.minimumRounds, envelope.rounds <= VaultEnvelope.maximumRounds else {
            throw VaultCryptoError.weakKDFParameters
        }
        return envelope
    }

    static func decryptVault(envelope: VaultEnvelope, key: SymmetricKey) throws -> VaultPayload {
        let plaintext = try open(envelope.ciphertext, using: key, authenticating: envelope.authenticatedHeader)
        do {
            return try JSONDecoder().decode(VaultPayload.self, from: plaintext)
        } catch {
            throw VaultCryptoError.decryptionFailed
        }
    }
}

// MARK: - CSPRNG Password Generator

enum PasswordGenerator {
    struct Options: Equatable, Sendable {
        var length: Int = 20
        var uppercase: Bool = true
        var lowercase: Bool = true
        var digits: Bool = true
        var symbols: Bool = true
        var avoidAmbiguous: Bool = false
    }

    private static let upper = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    private static let lower = Array("abcdefghijklmnopqrstuvwxyz")
    private static let digit = Array("0123456789")
    private static let symbol = Array("!@#$%^&*()-_=+[]{}|;:,.<>?")
    private static let ambiguous: Set<Character> = ["0", "O", "o", "1", "l", "I", "|"]

    static func generate(_ options: Options = Options()) throws -> String {
        var pools: [[Character]] = []
        if options.uppercase { pools.append(filter(upper, avoidAmbiguous: options.avoidAmbiguous)) }
        if options.lowercase { pools.append(filter(lower, avoidAmbiguous: options.avoidAmbiguous)) }
        if options.digits { pools.append(filter(digit, avoidAmbiguous: options.avoidAmbiguous)) }
        if options.symbols { pools.append(filter(symbol, avoidAmbiguous: options.avoidAmbiguous)) }
        pools.removeAll(where: \.isEmpty)
        guard !pools.isEmpty else { throw VaultCryptoError.emptyCharacterSet }

        let targetLength = min(max(options.length, pools.count), 128)
        let combined = pools.flatMap { $0 }
        var chars: [Character] = []
        chars.reserveCapacity(targetLength)

        // Guarantee at least one character from each enabled pool.
        for pool in pools {
            let idx = try randomIndex(upperBound: pool.count)
            chars.append(pool[idx])
        }
        while chars.count < targetLength {
            let idx = try randomIndex(upperBound: combined.count)
            chars.append(combined[idx])
        }
        // Unbiased Fisher-Yates shuffle using CSPRNG.
        for i in stride(from: chars.count - 1, through: 1, by: -1) {
            let j = try randomIndex(upperBound: i + 1)
            chars.swapAt(i, j)
        }
        return String(chars)
    }

    private static func filter(_ chars: [Character], avoidAmbiguous: Bool) -> [Character] {
        avoidAmbiguous ? chars.filter { !ambiguous.contains($0) } : chars
    }

    /// Rejection-sampled uniform random integer in `0..<upperBound` using `SecRandomCopyBytes`.
    private static func randomIndex(upperBound: Int) throws -> Int {
        guard upperBound > 1 else { return 0 }
        let bound = UInt32(upperBound)
        let limit = UInt32.max - (UInt32.max % bound)
        while true {
            var val: UInt32 = 0
            let status = withUnsafeMutableBytes(of: &val) { buf -> OSStatus in
                guard let base = buf.baseAddress else { return errSecParam }
                return SecRandomCopyBytes(kSecRandomDefault, MemoryLayout<UInt32>.size, base)
            }
            guard status == errSecSuccess else { throw VaultCryptoError.randomGenerationFailed }
            if val < limit {
                return Int(val % bound)
            }
        }
    }
}
