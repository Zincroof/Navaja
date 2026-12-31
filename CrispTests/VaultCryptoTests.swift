import CryptoKit
import Foundation
import XCTest

final class VaultCryptoTests: XCTestCase {
    // MARK: - Base32

    func testBase32DecodeAndFormatting() throws {
        let expected = Data("Hello!".utf8) + Data([0xDE, 0xAD, 0xBE, 0xEF])
        XCTAssertEqual(try Base32.decode("JBSWY3DPEHPK3PXP"), expected)
        XCTAssertEqual(try Base32.decode("jbsw-y3dp ehpk-3pxp"), expected)
        XCTAssertEqual(try Base32.decode("MZXW6==="), Data("foo".utf8))
        XCTAssertThrowsError(try Base32.decode(""))
        XCTAssertThrowsError(try Base32.decode("INVALID!189"))
        XCTAssertThrowsError(try Base32.decode("MZXW6=")) // invalid padded length
        XCTAssertThrowsError(try Base32.decode("AB")) // non-zero trailing bits
    }

    // MARK: - RFC 6238 Appendix B Test Vectors

    func testRFC6238Vectors() {
        let secretSHA1 = Data("12345678901234567890".utf8)
        let secretSHA256 = Data("12345678901234567890123456789012".utf8)
        let secretSHA512 = Data("1234567890123456789012345678901234567890123456789012345678901234".utf8)

        let t59 = Date(timeIntervalSince1970: 59)
        XCTAssertEqual(TOTPGenerator.code(secret: secretSHA1, date: t59, period: 30, digits: 8, algorithm: .sha1), "94287082")
        XCTAssertEqual(TOTPGenerator.code(secret: secretSHA256, date: t59, period: 30, digits: 8, algorithm: .sha256), "46119246")
        XCTAssertEqual(TOTPGenerator.code(secret: secretSHA512, date: t59, period: 30, digits: 8, algorithm: .sha512), "90693936")

        let t1111111109 = Date(timeIntervalSince1970: 1_111_111_109)
        XCTAssertEqual(TOTPGenerator.code(secret: secretSHA1, date: t1111111109, period: 30, digits: 8, algorithm: .sha1), "07081804")
        XCTAssertEqual(TOTPGenerator.code(secret: secretSHA256, date: t1111111109, period: 30, digits: 8, algorithm: .sha256), "68084774")
        XCTAssertEqual(TOTPGenerator.code(secret: secretSHA512, date: t1111111109, period: 30, digits: 8, algorithm: .sha512), "25091201")
    }

    func testOTPAuthURIParsing() throws {
        let uri = "otpauth://totp/GitHub:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&algorithm=SHA256&digits=8&period=60"
        let account = try OTPAuthURI.parse(uri)
        XCTAssertEqual(account.issuer, "GitHub")
        XCTAssertEqual(account.account, "alice@example.com")
        XCTAssertEqual(account.secretBase32, "JBSWY3DPEHPK3PXP")
        XCTAssertEqual(account.algorithm, .sha256)
        XCTAssertEqual(account.digits, 8)
        XCTAssertEqual(account.period, 60)

        XCTAssertThrowsError(try OTPAuthURI.parse("https://example.com"))
        XCTAssertThrowsError(try OTPAuthURI.parse("otpauth://hotp/Test:a?secret=JBSWY3DP"))
        XCTAssertThrowsError(try OTPAuthURI.parse("otpauth://totp/Test:a?secret=NOTVALID189"))
        XCTAssertThrowsError(try OTPAuthURI.parse("otpauth://totp/Test:a?secret=JBSWY3DP&digits=9"))
    }

    // MARK: - Vault AES-256-GCM & PBKDF2-HMAC-SHA256

    func testPBKDF2SHA256Vector() {
        // Standard RFC 7914 / PBKDF2-HMAC-SHA256 vector: password="password", salt="salt", c=1, dkLen=32
        let dk = VaultCrypto.pbkdf2SHA256(password: Data("password".utf8), salt: Data("salt".utf8), rounds: 1)
        let hex = dk.map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(hex, "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")

        // c=2
        let dk2 = VaultCrypto.pbkdf2SHA256(password: Data("password".utf8), salt: Data("salt".utf8), rounds: 2)
        let hex2 = dk2.map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(hex2, "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43")
    }

    func testPBKDF2SHA256KnownVectors() {
        func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
        // RFC 7914 section 11, first 32 of its 64 bytes.
        XCTAssertEqual(hex(VaultCrypto.pbkdf2SHA256(password: Data("passwd".utf8), salt: Data("salt".utf8), rounds: 1)),
                       "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc")
        XCTAssertEqual(hex(VaultCrypto.pbkdf2SHA256(password: Data("password".utf8), salt: Data("salt".utf8), rounds: 4096)),
                       "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
    }

    func testRoundLimitsKeepOldVaultsOpen() {
        XCTAssertEqual(VaultEnvelope.defaultRounds, 600_000)
        XCTAssertLessThanOrEqual(VaultEnvelope.minimumRounds, 150_000)
        XCTAssertEqual(VaultEnvelope.maximumRounds, 2_000_000)
    }

    func testVaultRoundTripAndTamperDetection() throws {
        let salt = try VaultCrypto.randomBytes(count: VaultEnvelope.saltLength)
        let rounds: UInt32 = 100_000 // minimum allowed for fast unit test
        let key = try VaultCrypto.deriveKey(passphrase: "correct-horse-battery-staple", salt: salt, rounds: rounds)

        let payload = VaultPayload(
            logins: [VaultLogin(title: "GitHub", username: "dev@example.com", password: "s3cr3t!Password")],
            totpAccounts: [TOTPAccount(issuer: "GitHub", account: "dev@example.com", secretBase32: "JBSWY3DPEHPK3PXP")]
        )

        let encoded = try VaultCrypto.encryptVault(payload: payload, key: key, salt: salt, rounds: rounds)
        let envelope = try VaultCrypto.decodeEnvelope(encoded)
        let decrypted = try VaultCrypto.decryptVault(envelope: envelope, key: key)
        XCTAssertEqual(decrypted, payload)

        // Wrong passphrase must fail decryption.
        let wrongKey = try VaultCrypto.deriveKey(passphrase: "wrong-passphrase", salt: salt, rounds: rounds)
        XCTAssertThrowsError(try VaultCrypto.decryptVault(envelope: envelope, key: wrongKey))

        // Tampering with authenticated header (rounds) must invalidate AES-GCM AAD tag.
        var tampered = envelope
        tampered.rounds = 200_000
        XCTAssertThrowsError(try VaultCrypto.decryptVault(envelope: tampered, key: key))

        // Weak KDF parameters must be rejected.
        XCTAssertThrowsError(try VaultCrypto.deriveKey(passphrase: "test", salt: salt, rounds: 1_000))
        XCTAssertThrowsError(try VaultCrypto.deriveKey(passphrase: "test", salt: Data([1, 2, 3]), rounds: 100_000))
    }

    // MARK: - Password Generator

    func testPasswordGeneratorGuaranteesAndOptions() throws {
        var opts = PasswordGenerator.Options(length: 24, uppercase: true, lowercase: true, digits: true, symbols: true, avoidAmbiguous: true)
        let pw = try PasswordGenerator.generate(opts)
        XCTAssertEqual(pw.count, 24)
        XCTAssertTrue(pw.contains(where: \.isUppercase))
        XCTAssertTrue(pw.contains(where: \.isLowercase))
        XCTAssertTrue(pw.contains(where: \.isNumber))
        XCTAssertTrue(pw.contains { "!@#$%^&*()-_=+[]{}|;:,.<>?".contains($0) })
        let ambiguous: Set<Character> = ["0", "O", "o", "1", "l", "I", "|"]
        XCTAssertFalse(pw.contains { ambiguous.contains($0) })

        opts = PasswordGenerator.Options(length: 16, uppercase: false, lowercase: false, digits: false, symbols: false)
        XCTAssertThrowsError(try PasswordGenerator.generate(opts))
    }

    // MARK: - Secure Sticky Note Model

    func testLockedFloatingNoteHidesTitleAndRoundTrips() throws {
        var note = FloatingNote(text: "", tint: .blue, frame: CGRect(x: 10, y: 20, width: 260, height: 220))
        note.isLocked = true
        note.encryptedText = Data([0xDE, 0xAD, 0xBE, 0xEF])
        XCTAssertFalse(note.isEmpty)
        XCTAssertEqual(note.title, "Locked Note")
        let decoded = try JSONDecoder().decode(FloatingNote.self, from: JSONEncoder().encode(note))
        XCTAssertEqual(decoded, note)
    }
}
