import AppKit
import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// Local-only encrypted Password Vault & 2FA / TOTP Authenticator.
/// Zero cloud, zero plaintext on disk, concealed auto-clearing clipboard, and optional Touch ID unlock.
@MainActor
final class LocalVaultService: ObservableObject {
    static let shared = LocalVaultService()

    private enum Keys {
        static let autoLock = "navaja.localVault.autoLockSeconds"
        static let touchID = "navaja.localVault.touchIDEnabled"
    }

    private enum KeychainAccount {
        static let service = "ca.navaja.vault"
        static let vaultKey = "vault.master.key"
        static let notesKey = "notes.lock.key"
    }

    private static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    static let clipboardClearSeconds = 30

    @Published private(set) var hasVault: Bool = false
    @Published private(set) var isUnlocked: Bool = false
    @Published private(set) var isBusy: Bool = false
    @Published private(set) var logins: [VaultLogin] = []
    @Published private(set) var totpAccounts: [TOTPAccount] = []
    @Published var errorMessage: String?
    @Published private(set) var statusMessage: String?
    @Published private(set) var clipboardClearRemaining: Int = 0
    /// Goes up with each lock: work started before one must not open the vault afterwards.
    @Published private(set) var lockGeneration = 0

    @Published var autoLockTimeout: VaultAutoLockTimeout {
        didSet {
            UserDefaults.standard.set(autoLockTimeout.rawValue, forKey: Keys.autoLock)
            resetIdleTimer()
        }
    }

    @Published private(set) var touchIDEnabled: Bool

    private let fileURL: URL
    private var activeKey: SymmetricKey?
    private var activeSalt: Data?
    private(set) var activeRounds: UInt32 = VaultEnvelope.defaultRounds
    private var idleLockTask: Task<Void, Never>?
    private var clipboardClearTask: Task<Void, Never>?
    private var copiedChangeCount: Int?

    init(fileURL: URL = URL.applicationSupportDirectory.appendingPathComponent("Navaja/vault.enc")) {
        self.fileURL = fileURL
        let savedTimeout = UserDefaults.standard.object(forKey: Keys.autoLock) as? Int
        self.autoLockTimeout = savedTimeout.flatMap(VaultAutoLockTimeout.init(rawValue:)) ?? .fiveMinutes
        self.touchIDEnabled = UserDefaults.standard.bool(forKey: Keys.touchID)
        self.hasVault = FileManager.default.fileExists(atPath: fileURL.path)
        observeSystemLock()
    }

    var statusSummary: String {
        if !hasVault { return "Not set up yet · 100% offline" }
        if isUnlocked {
            return "Unlocked · \(logins.count) passwords, \(totpAccounts.count) 2FA codes"
        }
        return "Locked · AES-256-GCM on this Mac"
    }

    var canUseBiometrics: Bool {
        let context = LAContext()
        var err: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err)
    }

    // MARK: - Vault Lifecycle

    func createVault(passphrase: String, enableTouchID: Bool) {
        guard !isBusy else { return }
        errorMessage = nil
        statusMessage = nil
        guard passphrase.count >= 8 else {
            errorMessage = "Use at least 8 characters for your master passphrase."
            return
        }
        guard !refuseExistingVault() else { return }
        isBusy = true
        let generation = lockGeneration
        let rounds = VaultEnvelope.defaultRounds
        Task { [weak self] in
            let result: Result<(SymmetricKey, Data, Data), Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let salt = try VaultCrypto.randomBytes(count: VaultEnvelope.saltLength)
                    let key = try VaultCrypto.deriveKey(passphrase: passphrase, salt: salt, rounds: rounds)
                    let encoded = try VaultCrypto.encryptVault(payload: VaultPayload(), key: key, salt: salt, rounds: rounds)
                    return .success((key, salt, encoded))
                } catch {
                    return .failure(error)
                }
            }.value
            guard let self else { return }
            self.isBusy = false
            switch result {
            case let .success((key, salt, encoded)):
                guard !self.refuseExistingVault() else { return }
                do {
                    try self.writeVaultFile(encoded)
                    guard generation == self.lockGeneration else {
                        self.hasVault = true
                        self.setTouchIDEnabled(false)
                        self.statusMessage = String(localized: "Vault created. Unlock it with your passphrase.")
                        return
                    }
                    self.activeKey = key
                    self.activeSalt = salt
                    self.activeRounds = rounds
                    self.logins = []
                    self.totpAccounts = []
                    self.hasVault = true
                    self.isUnlocked = true
                    self.resetIdleTimer()
                    self.setTouchIDEnabled(enableTouchID)
                    self.statusMessage = "Vault created on this Mac."
                } catch {
                    self.errorMessage = error.localizedDescription
                }
            case let .failure(error):
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func unlock(passphrase: String) {
        guard !isBusy else { return }
        errorMessage = nil
        statusMessage = nil
        guard !passphrase.isEmpty else {
            errorMessage = "Enter your master passphrase."
            return
        }
        isBusy = true
        let url = fileURL
        let generation = lockGeneration
        Task { [weak self] in
            let result: Result<(VaultPayload, SymmetricKey, VaultEnvelope), Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let data = try Data(contentsOf: url)
                    let envelope = try VaultCrypto.decodeEnvelope(data)
                    let key = try VaultCrypto.deriveKey(passphrase: passphrase, salt: envelope.salt, rounds: envelope.rounds)
                    let payload = try VaultCrypto.decryptVault(envelope: envelope, key: key)
                    return .success((payload, key, envelope))
                } catch {
                    return .failure(error)
                }
            }.value
            guard let self else { return }
            self.isBusy = false
            guard generation == self.lockGeneration else { return }
            switch result {
            case let .success((payload, key, envelope)):
                self.finishUnlock(payload: payload, key: key, envelope: envelope)
            case let .failure(error):
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func unlockWithTouchID() async {
        errorMessage = nil
        statusMessage = nil
        guard touchIDEnabled else {
            errorMessage = "Touch ID unlock is not enabled."
            return
        }
        let generation = lockGeneration
        let authenticated = await authenticateDeviceOwner(reason: "Unlock your Navaja Vault")
        guard generation == lockGeneration else { return }
        guard authenticated else {
            errorMessage = "Authentication cancelled."
            return
        }
        do {
            guard let keyData = readKeychainData(account: KeychainAccount.vaultKey), keyData.count == 32 else {
                errorMessage = "Keychain key not found. Unlock with your master passphrase."
                return
            }
            let key = SymmetricKey(data: keyData)
            let data = try Data(contentsOf: fileURL)
            let envelope = try VaultCrypto.decodeEnvelope(data)
            let payload = try VaultCrypto.decryptVault(envelope: envelope, key: key)
            finishUnlock(payload: payload, key: key, envelope: envelope)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setTouchIDEnabled(_ enabled: Bool) {
        if enabled {
            guard let key = activeKey else {
                errorMessage = "Unlock the vault first to enable Touch ID."
                return
            }
            let keyData = key.withUnsafeBytes { Data($0) }
            if saveKeychainData(keyData, account: KeychainAccount.vaultKey) {
                touchIDEnabled = true
                UserDefaults.standard.set(true, forKey: Keys.touchID)
                statusMessage = "Touch ID / Mac password unlock enabled."
            } else {
                errorMessage = "Could not save vault key to Keychain."
            }
        } else {
            deleteKeychainItem(account: KeychainAccount.vaultKey)
            touchIDEnabled = false
            UserDefaults.standard.set(false, forKey: Keys.touchID)
        }
    }

    func changeMasterPassphrase(newPassphrase: String) {
        guard !isBusy else { return }
        errorMessage = nil
        statusMessage = nil
        guard isUnlocked else {
            errorMessage = "Unlock the vault first."
            return
        }
        guard newPassphrase.count >= 8 else {
            errorMessage = "Use at least 8 characters for your new passphrase."
            return
        }
        isBusy = true
        let rounds = VaultEnvelope.defaultRounds
        let generation = lockGeneration
        Task { [weak self] in
            let result: Result<(SymmetricKey, Data), Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let salt = try VaultCrypto.randomBytes(count: VaultEnvelope.saltLength)
                    let newKey = try VaultCrypto.deriveKey(passphrase: newPassphrase, salt: salt, rounds: rounds)
                    return .success((newKey, salt))
                } catch {
                    return .failure(error)
                }
            }.value
            guard let self else { return }
            self.isBusy = false
            guard generation == self.lockGeneration, self.isUnlocked else {
                self.errorMessage = String(localized: "Vault locked before the passphrase changed. Nothing was changed.")
                return
            }
            switch result {
            case let .success((newKey, salt)):
                do {
                    // Encrypted now, not before: entries saved during key derivation are included.
                    let payload = VaultPayload(logins: self.logins, totpAccounts: self.totpAccounts)
                    let encoded = try VaultCrypto.encryptVault(payload: payload, key: newKey, salt: salt, rounds: rounds)
                    try self.writeVaultFile(encoded)
                    self.activeKey = newKey
                    self.activeSalt = salt
                    self.activeRounds = rounds
                    if self.touchIDEnabled {
                        let keyData = newKey.withUnsafeBytes { Data($0) }
                        if !self.saveKeychainData(keyData, account: KeychainAccount.vaultKey) {
                            self.setTouchIDEnabled(false)
                            self.errorMessage = "Master passphrase updated, but Touch ID key could not be updated and was turned off."
                            self.resetIdleTimer()
                            return
                        }
                    }
                    self.statusMessage = "Master passphrase updated."
                    self.resetIdleTimer()
                } catch {
                    self.errorMessage = error.localizedDescription
                }
            case let .failure(error):
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func lock() {
        lockGeneration += 1
        idleLockTask?.cancel()
        idleLockTask = nil
        clearCopiedClipboardIfOwned()
        activeKey = nil
        activeSalt = nil
        logins = []
        totpAccounts = []
        isUnlocked = false
        errorMessage = nil
        statusMessage = nil
    }

    func clearCopiedClipboardIfOwned() {
        clipboardClearTask?.cancel()
        clipboardClearTask = nil
        clipboardClearRemaining = 0
        if let owned = copiedChangeCount, owned == NSPasteboard.general.changeCount {
            NSPasteboard.general.clearContents()
        }
        copiedChangeCount = nil
    }

    func noteUserActivity() {
        if isUnlocked { resetIdleTimer() }
    }

    // MARK: - Logins CRUD

    @discardableResult
    func saveLogin(_ login: VaultLogin) -> Bool {
        guard isUnlocked else {
            errorMessage = "Vault locked before saving. Unlock and try again."
            return false
        }
        errorMessage = nil
        let before = logins
        var updated = login
        updated.updatedAt = Date()
        if let idx = logins.firstIndex(where: { $0.id == updated.id }) {
            logins[idx] = updated
        } else {
            logins.insert(updated, at: 0)
        }
        guard persistVault() else {
            logins = before
            return false
        }
        return true
    }

    @discardableResult
    func deleteLogin(_ id: UUID) -> Bool {
        guard isUnlocked else { return false }
        errorMessage = nil
        let before = logins
        logins.removeAll { $0.id == id }
        guard persistVault() else {
            logins = before
            return false
        }
        return true
    }

    // MARK: - 2FA / TOTP CRUD

    func addTOTPFromURI(_ rawURI: String) -> Bool {
        errorMessage = nil
        guard isUnlocked else { return false }
        do {
            let account = try OTPAuthURI.parse(rawURI)
            totpAccounts.append(account)
            guard persistVault() else {
                totpAccounts.removeLast()
                return false
            }
            statusMessage = "Added 2FA for \(account.displayTitle)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func addTOTPManual(issuer: String, account: String, secretBase32: String, digits: Int, period: Int, algorithm: TOTPAlgorithm) -> Bool {
        errorMessage = nil
        guard isUnlocked else { return false }
        do {
            _ = try Base32.decode(secretBase32)
            let cleaned = secretBase32.uppercased().filter { $0 != " " && $0 != "-" }
            let item = TOTPAccount(
                issuer: issuer.trimmingCharacters(in: .whitespaces),
                account: account.trimmingCharacters(in: .whitespaces),
                secretBase32: cleaned,
                digits: digits,
                period: period,
                algorithm: algorithm
            )
            totpAccounts.append(item)
            guard persistVault() else {
                totpAccounts.removeLast()
                return false
            }
            statusMessage = "Added 2FA for \(item.displayTitle)."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func deleteTOTP(_ id: UUID) -> Bool {
        guard isUnlocked else { return false }
        errorMessage = nil
        let before = totpAccounts
        totpAccounts.removeAll { $0.id == id }
        guard persistVault() else {
            totpAccounts = before
            return false
        }
        return true
    }

    // MARK: - Concealed Auto-Clearing Clipboard

    func copySecret(_ secret: String, label: String = "Secret") {
        let pb = NSPasteboard.general
        // Stays on this Mac: Universal Clipboard would offer it to the user's other devices.
        pb.prepareForNewContents(with: .currentHostOnly)
        pb.setString(secret, forType: .string)
        // Standard pasteboard markers so clipboard managers (including Navaja's own) skip recording this secret.
        pb.setData(Data(), forType: Self.concealedType)
        pb.setData(Data(), forType: Self.transientType)

        let changeCount = pb.changeCount
        copiedChangeCount = changeCount
        statusMessage = "\(label) copied — clears in \(Self.clipboardClearSeconds)s."
        noteUserActivity()

        clipboardClearTask?.cancel()
        clipboardClearRemaining = Self.clipboardClearSeconds
        clipboardClearTask = Task { [weak self] in
            for remaining in stride(from: Self.clipboardClearSeconds - 1, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.clipboardClearRemaining = remaining
            }
            guard !Task.isCancelled, let self else { return }
            if self.copiedChangeCount == NSPasteboard.general.changeCount {
                NSPasteboard.general.clearContents()
                self.statusMessage = "Clipboard cleared."
            }
            self.copiedChangeCount = nil
        }
    }

    // MARK: - Secure Sticky Notes Keychain & Biometrics

    /// Authenticates the Mac owner with Touch ID or login password.
    func authenticateDeviceOwner(reason: String) async -> Bool {
        let context = LAContext()
        var err: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            return false
        }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { @Sendable success, _ in
                continuation.resume(returning: success)
            }
        }
    }

    /// Returns (or lazily creates) the 256-bit AES-GCM key for locked Floating Notes in macOS Keychain.
    /// Never overwrites an existing key: only creates when Keychain explicitly returns `errSecItemNotFound`.
    func notesLockKey(createIfMissing: Bool) -> SymmetricKey? {
        let (existing, status) = readKeychainDataWithStatus(account: KeychainAccount.notesKey)
        if status == errSecSuccess, let existing, existing.count == 32 {
            return SymmetricKey(data: existing)
        }
        guard createIfMissing, status == errSecItemNotFound,
              let fresh = try? VaultCrypto.randomBytes(count: 32) else { return nil }
        guard addKeychainDataOnly(fresh, account: KeychainAccount.notesKey) else { return nil }
        return SymmetricKey(data: fresh)
    }

    // MARK: - Private Helpers

    private func finishUnlock(payload: VaultPayload, key: SymmetricKey, envelope: VaultEnvelope) {
        activeKey = key
        activeSalt = envelope.salt
        activeRounds = envelope.rounds
        logins = payload.logins
        totpAccounts = payload.totpAccounts
        hasVault = true
        isUnlocked = true
        errorMessage = nil
        resetIdleTimer()
    }

    private func refuseExistingVault() -> Bool {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return false }
        hasVault = true
        errorMessage = String(localized: "A vault already exists on this Mac. Unlock it instead.")
        return true
    }

    private func persistVault() -> Bool {
        guard isUnlocked, let key = activeKey, let salt = activeSalt else { return false }
        do {
            let payload = VaultPayload(logins: logins, totpAccounts: totpAccounts)
            let encoded = try VaultCrypto.encryptVault(payload: payload, key: key, salt: salt, rounds: activeRounds)
            try writeVaultFile(encoded)
            resetIdleTimer()
            return true
        } catch {
            statusMessage = nil
            errorMessage = String(localized: "Could not save vault: \(error.localizedDescription)")
            return false
        }
    }

    private func writeVaultFile(_ data: Data) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        // The new contents are on disk by now, so a failure here must not be reported as a failed save.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    private func resetIdleTimer() {
        idleLockTask?.cancel()
        idleLockTask = nil
        guard isUnlocked, autoLockTimeout.rawValue > 0 else { return }
        let seconds = autoLockTimeout.rawValue
        idleLockTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            self.lock()
        }
    }

    private func observeSystemLock() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.lock() }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.lock() }
        }
    }

    // MARK: - Keychain

    private func saveKeychainData(_ data: Data, account: String) -> Bool {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainAccount.service,
            kSecAttrAccount as String: account
        ]
        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        guard updateStatus == errSecItemNotFound else {
            return false
        }
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    private func addKeychainDataOnly(_ data: Data, account: String) -> Bool {
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainAccount.service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    private func readKeychainData(account: String) -> Data? {
        let (data, status) = readKeychainDataWithStatus(account: account)
        return status == errSecSuccess ? data : nil
    }

    private func readKeychainDataWithStatus(account: String) -> (Data?, OSStatus) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainAccount.service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return (nil, status) }
        return (result as? Data, status)
    }

    private func deleteKeychainItem(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: KeychainAccount.service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
