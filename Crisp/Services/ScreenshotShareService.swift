import AppKit
import Foundation
import Security

/// Opt-in Screenshot Share Links uploader.
/// Never uploads automatically — only runs when the user explicitly clicks "Share Link".
@MainActor
final class ScreenshotShareService: ObservableObject {
    static let shared = ScreenshotShareService()

    private enum Keys {
        static let config = "navaja.screenshotShare.config"
    }

    private enum Keychain {
        static let service = "ca.navaja.screenshotshare"
        static let bearerToken = "custom.bearer.token"
        static let bearerTokenHost = "custom.bearer.token.host"
    }

    @Published var config: ScreenshotShareConfig {
        didSet {
            if let data = try? JSONEncoder().encode(config) {
                UserDefaults.standard.set(data, forKey: Keys.config)
            }
        }
    }

    @Published private(set) var history: [SharedLinkRecord] = []
    @Published private(set) var isUploading = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var hasBearerToken = false

    private let historyURL: URL

    init(historyURL: URL = URL.applicationSupportDirectory.appendingPathComponent("Navaja/shared-links.json")) {
        self.historyURL = historyURL
        if let data = UserDefaults.standard.data(forKey: Keys.config),
           let decoded = try? JSONDecoder().decode(ScreenshotShareConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = ScreenshotShareConfig()
        }
        loadHistory()
    }

    /// Read when the settings open, so the Keychain is left alone while the feature is off.
    func loadTokenState() {
        hasBearerToken = readKeychainString(account: Keychain.bearerToken) != nil
    }

    func saveBearerToken(_ token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteKeychainItem(account: Keychain.bearerToken)
            deleteKeychainItem(account: Keychain.bearerTokenHost)
            hasBearerToken = false
            statusMessage = "Removed upload token from Keychain."
        } else if let host = ScreenshotShareCore.validateEndpointURL(config.customEndpointURL)?.host?.lowercased(),
                  saveKeychainString(trimmed, account: Keychain.bearerToken),
                  saveKeychainString(host, account: Keychain.bearerTokenHost) {
            hasBearerToken = true
            statusMessage = "Saved upload token to Keychain for \(host)."
        } else {
            statusMessage = "Enter a valid HTTPS endpoint URL before saving a token."
        }
    }

    func clearHistory() {
        history = []
        saveHistory()
        statusMessage = "Cleared local share link history."
    }

    func removeRecord(_ id: UUID) {
        history.removeAll { $0.id == id }
        saveHistory()
    }

    /// Uploads a rendered PNG only when explicitly triggered by the user.
    func upload(pngData: Data, filename: String) async -> String? {
        guard config.isEnabled else {
            statusMessage = "Enable Screenshot Share Links in settings first."
            return nil
        }
        guard !isUploading else { return nil }
        if config.provider == .customHTTPS, ScreenshotShareCore.validateEndpointURL(config.customEndpointURL) == nil {
            statusMessage = "Enter a valid HTTPS upload endpoint URL in Share Links settings."
            return nil
        }
        guard OnlineNotice.screenshotShare.accept() else {
            statusMessage = String(localized: "Upload cancelled.")
            return nil
        }
        isUploading = true
        statusMessage = "Uploading screenshot…"
        defer { isUploading = false }

        let currentConfig = config
        let boundary = "NavajaBoundary-\(UUID().uuidString)"
        let endpoint: URL
        let body: Data
        var authHeader: String?

        switch currentConfig.provider {
        case .tempExpiring:
            endpoint = ScreenshotShareCore.litterboxEndpoint
            body = ScreenshotShareCore.buildMultipartBody(
                boundary: boundary,
                fields: [
                    (name: "reqtype", value: "fileupload"),
                    (name: "time", value: currentConfig.expiry.rawValue)
                ],
                fileField: "fileToUpload",
                filename: filename,
                mimeType: "image/png",
                fileData: pngData
            )

        case .customHTTPS:
            guard let validated = ScreenshotShareCore.validateEndpointURL(currentConfig.customEndpointURL) else {
                statusMessage = "Enter a valid HTTPS upload endpoint URL in Share Links settings."
                return nil
            }
            endpoint = validated
            let savedHost = readKeychainString(account: Keychain.bearerTokenHost)
            if let host = validated.host?.lowercased(), savedHost == host,
               let token = readKeychainString(account: Keychain.bearerToken) {
                authHeader = "Bearer \(token)"
            }
            body = ScreenshotShareCore.buildMultipartBody(
                boundary: boundary,
                fields: [
                    (name: "expires", value: currentConfig.expiry.rawValue)
                ],
                fileField: currentConfig.customFormField,
                filename: filename,
                mimeType: "image/png",
                fileData: pngData
            )
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(String(Int(currentConfig.expiry.seconds)), forHTTPHeaderField: "X-Expires-Seconds")
        if let authHeader {
            request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body

        do {
            let (bytes, response) = try await URLSession.unsaved.bytes(for: request, delegate: ShareRedirectGuard(endpoint: endpoint))
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                statusMessage = "Upload failed (HTTP \(code))."
                return nil
            }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > ScreenshotShareCore.maxResponseBytes {
                    bytes.task.cancel()
                    statusMessage = String(localized: "Upload failed. The server's reply was too large.")
                    return nil
                }
            }
            guard let shareURL = ScreenshotShareCore.extractLink(
                from: data,
                jsonKeyPath: currentConfig.customResponseKeyPath,
                requiredHost: currentConfig.provider == .tempExpiring ? ScreenshotShareCore.litterboxLinkHost : nil
            ) else {
                statusMessage = "Upload succeeded, but no valid URL was found in the response."
                return nil
            }

            let now = Date()
            let record = SharedLinkRecord(
                url: shareURL,
                filename: filename,
                provider: currentConfig.provider,
                createdAt: now,
                expiresAt: now.addingTimeInterval(currentConfig.expiry.seconds)
            )
            history.insert(record, at: 0)
            if history.count > 50 { history = Array(history.prefix(50)) }
            saveHistory()

            if currentConfig.copyLinkAutomatically {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(shareURL, forType: .string)
                statusMessage = "Share link copied to clipboard."
            } else {
                statusMessage = "Uploaded: \(shareURL)"
            }
            return shareURL
        } catch {
            statusMessage = "Upload failed: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - Persistence & Keychain

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let list = try? JSONDecoder().decode([SharedLinkRecord].self, from: data) else {
            return
        }
        history = list
    }

    private func saveHistory() {
        do {
            try FileManager.default.createDirectory(at: historyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: historyURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyURL.path)
        } catch {
            statusMessage = "Could not save link history."
        }
    }

    private func saveKeychainString(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keychain.service,
            kSecAttrAccount as String: account
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attrs as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = baseQuery
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private func readKeychainString(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keychain.service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deleteKeychainItem(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keychain.service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

private final class ShareRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    let endpoint: URL

    init(endpoint: URL) { self.endpoint = endpoint }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let next = request.url, ScreenshotShareCore.allowsRedirect(from: endpoint, to: next) else { return nil }
        return request
    }
}
