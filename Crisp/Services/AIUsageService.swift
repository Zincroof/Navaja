import Foundation
import Security

/// Local-first AI Usage Tracker for Claude Code, Codex CLI, and optional opt-in OpenAI API spend sync.
/// Zero background CPU when off; never makes any network request unless `allowOnlineSync` is explicitly enabled.
@MainActor
final class AIUsageService: ObservableObject {
    static let shared = AIUsageService()
    /// Lets quitting skip a service that was never used.
    private(set) static var isLoaded = false

    private enum Keys {
        static let config = "navaja.aiUsage.config"
    }

    private enum Keychain {
        static let service = "ca.navaja.aiusage"
        static let openAIAdminKey = "openai.admin.key"
    }

    @Published var config: AIUsageConfig {
        didSet {
            // Set again only when something changed: this runs again for every set, without end otherwise.
            var valid = config
            valid.dailyBudgetUSD = max(0, valid.dailyBudgetUSD)
            valid.monthlyBudgetUSD = max(0, valid.monthlyBudgetUSD)
            valid.refreshMinutes = min(max(valid.refreshMinutes, 5), 120)
            if valid.allowOnlineSync && !OnlineNotice.aiUsage.isAccepted {
                valid.allowOnlineSync = false
            }
            if valid != config { config = valid }
            if let data = try? JSONEncoder().encode(config) {
                UserDefaults.standard.set(data, forKey: Keys.config)
            }
            if config.isEnabled != oldValue.isEnabled || config.refreshMinutes != oldValue.refreshMinutes {
                rescheduleTimer()
            }
            if oldValue.isEnabled && !config.isEnabled {
                stop()
            }
            if !config.allowOnlineSync && oldValue.allowOnlineSync {
                refreshTask?.cancel()
                isRefreshing = false
            }
            if config.allowOnlineSync && !oldValue.allowOnlineSync {
                hasOpenAIKey = readKeychainString(account: Keychain.openAIAdminKey) != nil
            }
        }
    }

    @Published private(set) var summary = AIUsageSummary()
    @Published private(set) var isRefreshing = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var hasOpenAIKey = false

    private var refreshTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var scanner: AIUsageScanner?

    private init() {
        var saved = Self.savedConfig() ?? AIUsageConfig()
        if !OnlineNotice.aiUsage.isAccepted { saved.allowOnlineSync = false }
        self.config = saved
        if saved.allowOnlineSync {
            self.hasOpenAIKey = readKeychainString(account: Keychain.openAIAdminKey) != nil
        }
        Self.isLoaded = true
    }

    private static func savedConfig() -> AIUsageConfig? {
        UserDefaults.standard.data(forKey: Keys.config).flatMap { try? JSONDecoder().decode(AIUsageConfig.self, from: $0) }
    }

    static func startIfEnabled() {
        guard savedConfig()?.isEnabled == true else { return }
        shared.rescheduleTimer()
        shared.refreshNow()
    }

    func stop() {
        timerTask?.cancel()
        timerTask = nil
        refreshTask?.cancel()
        refreshTask = nil
        isRefreshing = false
        scanner = nil
    }

    /// Turning sync on asks first.
    func setOnlineSync(_ on: Bool) {
        guard !on || OnlineNotice.aiUsage.accept() else { return }
        config.allowOnlineSync = on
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

        let scanner = self.scanner ?? AIUsageScanner()
        self.scanner = scanner

        refreshTask = Task(priority: .utility) { [weak self] in
            let localResult = await scanner.scan(
                scanClaude: currentConfig.scanClaudeLocal,
                scanCodex: currentConfig.scanCodexLocal
            )

            guard !Task.isCancelled, let self else { return }

            var records = localResult.records
            var onlineNote: String?

            // Re-check live opt-in toggle immediately before any network call.
            if self.config.allowOnlineSync, OnlineNotice.aiUsage.isAccepted,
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

    // MARK: - Opt-In Online OpenAI Organization Costs

    private nonisolated static func fetchOpenAIMonthlyCostUSD(adminKey: String) async throws -> Double {
        let start = Int(Calendar.current.date(byAdding: .day, value: -30, to: Date())?.timeIntervalSince1970 ?? 0)
        guard let url = URL(string: "https://api.openai.com/v1/organization/costs?start_time=\(start)&limit=31") else {
            return 0
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Bearer \(adminKey)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.unsaved.data(for: request)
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

// MARK: - Local JSONL Scanner

/// Reads the local logs off the main thread and remembers what it has read.
private actor AIUsageScanner {
    private var cache: [String: AIUsageFileScan] = [:]

    func scan(scanClaude: Bool, scanCodex: Bool) -> (records: [AIUsageRecord], fileCount: Int) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let cutoff = Calendar.current.date(byAdding: .day, value: -31, to: Date()) ?? Date.distantPast
        var records: [AIUsageRecord] = []
        var seen: [String: AIUsageFileScan] = [:]
        var roots: [(AIProviderKind, String)] = []
        if scanClaude { roots.append((.claudeCode, ".claude/projects")) }
        if scanCodex { roots.append((.codexCLI, ".codex/sessions")) }

        for (provider, folder) in roots {
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
            guard let enumerator = FileManager.default.enumerator(
                at: home.appendingPathComponent(folder, isDirectory: true),
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            ) else { continue }

            while let url = enumerator.nextObject() as? URL {
                if Task.isCancelled { return ([], 0) }
                autoreleasepool {
                    guard url.pathExtension.lowercased() == "jsonl",
                          let values = try? url.resourceValues(forKeys: keys),
                          values.isRegularFile == true,
                          let modified = values.contentModificationDate, modified >= cutoff,
                          let size = values.fileSize,
                          let scan = try? AIUsageFileScan.read(url, provider: provider, size: size, modified: modified, previous: cache[url.path])
                    else { return }
                    cache[url.path] = scan
                    seen[url.path] = scan
                    records.append(contentsOf: scan.records)
                }
            }
        }

        if Task.isCancelled { return ([], 0) }
        cache = seen
        return (records, seen.count)
    }
}
