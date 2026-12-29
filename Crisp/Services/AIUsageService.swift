import Foundation
import Security

/// Local-first AI Usage Tracker for Claude Code, Codex CLI, and optional opt-in OpenAI API spend sync.
/// Zero background CPU when off; never makes any network request unless `allowOnlineSync` is explicitly enabled.
@MainActor
final class AIUsageService: ObservableObject {
    static let shared = AIUsageService()

    private enum Keys {
        static let config = "navaja.aiUsage.config"
    }

    private enum Keychain {
        static let service = "ca.navaja.aiusage"
        static let openAIAdminKey = "openai.admin.key"
    }

    @Published var config: AIUsageConfig {
        didSet {
            config.dailyBudgetUSD = max(0, config.dailyBudgetUSD)
            config.monthlyBudgetUSD = max(0, config.monthlyBudgetUSD)
            config.refreshMinutes = min(max(config.refreshMinutes, 5), 120)
            if let data = try? JSONEncoder().encode(config) {
                UserDefaults.standard.set(data, forKey: Keys.config)
            }
            if config.isEnabled != oldValue.isEnabled || config.refreshMinutes != oldValue.refreshMinutes {
                rescheduleTimer()
            }
            if !config.allowOnlineSync && oldValue.allowOnlineSync {
                refreshTask?.cancel()
                isRefreshing = false
            }
        }
    }

    @Published private(set) var summary = AIUsageSummary()
    @Published private(set) var isRefreshing = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var hasOpenAIKey = false

    private var refreshTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Keys.config),
           let decoded = try? JSONDecoder().decode(AIUsageConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = AIUsageConfig()
        }
        self.hasOpenAIKey = readKeychainString(account: Keychain.openAIAdminKey) != nil
    }

    static func startIfEnabled() {
        if shared.config.isEnabled {
            shared.rescheduleTimer()
            shared.refreshNow()
        }
    }

    func stop() {
        timerTask?.cancel()
        timerTask = nil
        refreshTask?.cancel()
        refreshTask = nil
    }

    func saveOpenAIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteKeychainItem(account: Keychain.openAIAdminKey)
            hasOpenAIKey = false
            statusMessage = "Removed OpenAI Admin API key from Keychain."
        } else if saveKeychainString(trimmed, account: Keychain.openAIAdminKey) {
            hasOpenAIKey = true
            statusMessage = "Saved OpenAI Admin API key to Keychain."
        } else {
            statusMessage = "Could not save key to Keychain."
        }
    }

    func refreshNow() {
        refreshTask?.cancel()
        let currentConfig = config
        isRefreshing = true
        statusMessage = nil

        refreshTask = Task { [weak self] in
            let localResult = await Task.detached(priority: .utility) {
                Self.scanLocalLogs(
                    scanClaude: currentConfig.scanClaudeLocal,
                    scanCodex: currentConfig.scanCodexLocal
                )
            }.value

            guard !Task.isCancelled, let self else { return }

            var records = localResult.records
            var onlineNote: String?

            // Re-check live opt-in toggle immediately before any network call.
            if self.config.allowOnlineSync,
               let apiKey = self.readKeychainString(account: Keychain.openAIAdminKey),
               !apiKey.isEmpty {
                do {
                    let onlineCost = try await Self.fetchOpenAIMonthlyCostUSD(adminKey: apiKey)
                    guard !Task.isCancelled, self.config.allowOnlineSync else { return }
                    if onlineCost > 0 {
                        // Bucketed into the 30-day window (2 days ago so it doesn't distort today's spend).
                        let anchor = Calendar.current.date(byAdding: .day, value: -2, to: Date()) ?? Date()
                        records.append(AIUsageRecord(
                            provider: .openAIAPI,
                            model: "openai-org-billing",
                            timestamp: anchor,
                            inputTokens: 0,
                            outputTokens: 0,
                            cacheReadTokens: 0,
                            cacheWriteTokens: 0,
                            explicitCostUSD: onlineCost
                        ))
                        onlineNote = "Synced OpenAI API 30d spend (\(AIUsageCore.formatUSD(onlineCost))) + \(localResult.fileCount) local files."
                    }
                } catch {
                    onlineNote = "Online sync error: \(error.localizedDescription)"
                }
            }

            guard !Task.isCancelled else { return }
            self.summary = AIUsageCore.aggregate(records: records, scannedFiles: localResult.fileCount)
            self.isRefreshing = false
            self.statusMessage = onlineNote ?? "Scanned \(localResult.fileCount) local session files."
        }
    }

    private func rescheduleTimer() {
        timerTask?.cancel()
        timerTask = nil
        guard config.isEnabled else { return }
        let minutes = config.refreshMinutes
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(minutes * 60))
                guard !Task.isCancelled, let self, self.config.isEnabled else { return }
                self.refreshNow()
            }
        }
    }

    // MARK: - Local JSONL Scanner

    private nonisolated static func scanLocalLogs(scanClaude: Bool, scanCodex: Bool) -> (records: [AIUsageRecord], fileCount: Int) {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let cutoff = Calendar.current.date(byAdding: .day, value: -31, to: Date()) ?? Date.distantPast
        let maxFilesPerProvider = 150
        let maxEntriesEnumerated = 2_000
        let maxFileBytes = 8 * 1024 * 1024 // 8 MB per file
        let maxTotalBytesPerProvider = 32 * 1024 * 1024 // 32 MB aggregate cap per provider

        var records: [AIUsageRecord] = []
        var fileCount = 0

        func collectJSONL(under root: URL) -> [(url: URL, modDate: Date, bytes: Int)] {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { return [] }

            var found: [(URL, Date, Int)] = []
            var visited = 0
            for case let url as URL in enumerator {
                visited += 1
                if visited > maxEntriesEnumerated { break }
                guard url.pathExtension.lowercased() == "jsonl" else { continue }
                guard let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
                      vals.isRegularFile == true,
                      let mod = vals.contentModificationDate, mod >= cutoff,
                      let bytes = vals.fileSize, bytes <= maxFileBytes else {
                    continue
                }
                found.append((url, mod, bytes))
            }
            return found.sorted { $0.1 > $1.1 }.prefix(maxFilesPerProvider).map { $0 }
        }

        if scanClaude {
            let claudeDir = home.appendingPathComponent(".claude/projects", isDirectory: true)
            var bytesRead = 0
            for item in collectJSONL(under: claudeDir) {
                guard bytesRead + item.bytes <= maxTotalBytesPerProvider else { break }
                bytesRead += item.bytes
                fileCount += 1
                if let text = try? String(contentsOf: item.url, encoding: .utf8) {
                    records.append(contentsOf: AIUsageCore.parseClaudeJSONL(text, fallbackDate: item.modDate))
                }
            }
        }

        if scanCodex {
            let codexDir = home.appendingPathComponent(".codex/sessions", isDirectory: true)
            var bytesRead = 0
            for item in collectJSONL(under: codexDir) {
                guard bytesRead + item.bytes <= maxTotalBytesPerProvider else { break }
                bytesRead += item.bytes
                fileCount += 1
                if let text = try? String(contentsOf: item.url, encoding: .utf8) {
                    records.append(contentsOf: AIUsageCore.parseCodexJSONL(text, fallbackDate: item.modDate))
                }
            }
        }

        return (records, fileCount)
    }

    // MARK: - Opt-In Online OpenAI Organization Costs

    private nonisolated static func fetchOpenAIMonthlyCostUSD(adminKey: String) async throws -> Double {
        let start = Int(Calendar.current.date(byAdding: .day, value: -30, to: Date())?.timeIntervalSince1970 ?? 0)
        guard let url = URL(string: "https://api.openai.com/v1/organization/costs?start_time=\(start)&limit=31") else {
            return 0
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Bearer \(adminKey)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "AIUsageService", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"])
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let buckets = json["data"] as? [[String: Any]] else {
            return 0
        }
        var total = 0.0
        for bucket in buckets {
            if let results = bucket["results"] as? [[String: Any]] {
                for r in results {
                    if let amount = r["amount"] as? [String: Any], let val = amount["value"] as? Double {
                        total += val
                    }
                }
            }
        }
        return total
    }

    // MARK: - Keychain Helpers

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
