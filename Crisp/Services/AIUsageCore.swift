import Foundation

/// Pure local-first AI usage parsing, token/cost aggregation, and formatting.
/// Zero network or AppKit dependency so all parsers and budget calculations are unit-testable.
enum AIProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case claudeCode = "Claude Code"
    case codexCLI = "Codex CLI"
    case openAIAPI = "OpenAI API"
    case anthropicAPI = "Anthropic API"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .claudeCode: return "sparkles"
        case .codexCLI: return "terminal"
        case .openAIAPI: return "globe"
        case .anthropicAPI: return "cpu"
        }
    }
}

struct AIUsageRecord: Equatable, Sendable {
    let provider: AIProviderKind
    let model: String
    let timestamp: Date
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int
    let cacheWriteTokens: Int
    var explicitCostUSD: Double? = nil

    var totalTokens: Int {
        inputTokens + outputTokens + cacheReadTokens + cacheWriteTokens
    }
}

struct AIProviderUsage: Identifiable, Equatable, Sendable {
    var id: AIProviderKind { provider }
    let provider: AIProviderKind
    let inputTokens: Int
    let outputTokens: Int
    let cacheTokens: Int
    let estimatedCostUSD: Double
    let recordCount: Int

    var totalTokens: Int { inputTokens + outputTokens + cacheTokens }
}

struct AIUsageSummary: Equatable, Sendable {
    var todayTokens: Int = 0
    var todayCostUSD: Double = 0
    var monthTokens: Int = 0
    var monthCostUSD: Double = 0
    var byProvider: [AIProviderUsage] = []
    var scannedFiles: Int = 0
    var updatedAt: Date?

    func budgetProgress(dailyLimitUSD: Double) -> Double {
        guard dailyLimitUSD > 0 else { return 0 }
        return min(max(todayCostUSD / dailyLimitUSD, 0), 1)
    }

    func monthlyProgress(monthlyLimitUSD: Double) -> Double {
        guard monthlyLimitUSD > 0 else { return 0 }
        return min(max(monthCostUSD / monthlyLimitUSD, 0), 1)
    }
}

struct AIUsageConfig: Codable, Equatable, Sendable {
    var isEnabled: Bool = false
    var scanClaudeLocal: Bool = true
    var scanCodexLocal: Bool = true
    var allowOnlineSync: Bool = false
    var dailyBudgetUSD: Double = 10.0
    var monthlyBudgetUSD: Double = 100.0
    var refreshMinutes: Int = 15
}

enum AIUsageCore {
    /// Approximate per-1M-token USD rates (input, output, cacheRead, cacheWrite).
    struct ModelRates: Equatable, Sendable {
        let inputPerMillion: Double
        let outputPerMillion: Double
        let cacheReadPerMillion: Double
        let cacheWritePerMillion: Double
    }

    static func rates(for model: String) -> ModelRates {
        let m = model.lowercased()
        if m.contains("opus") {
            return ModelRates(inputPerMillion: 15.0, outputPerMillion: 75.0, cacheReadPerMillion: 1.5, cacheWritePerMillion: 18.75)
        } else if m.contains("haiku") {
            return ModelRates(inputPerMillion: 0.8, outputPerMillion: 4.0, cacheReadPerMillion: 0.08, cacheWritePerMillion: 1.0)
        } else if m.contains("claude") || m.contains("sonnet") {
            return ModelRates(inputPerMillion: 3.0, outputPerMillion: 15.0, cacheReadPerMillion: 0.3, cacheWritePerMillion: 3.75)
        } else if m.contains("luna") || m.contains("mini") || m.contains("nano") || m.contains("flash") {
            return ModelRates(inputPerMillion: 0.25, outputPerMillion: 1.0, cacheReadPerMillion: 0.03, cacheWritePerMillion: 0.25)
        } else if m.contains("gpt") || m.contains("codex") || m.contains("o3") || m.contains("o4") {
            return ModelRates(inputPerMillion: 2.5, outputPerMillion: 10.0, cacheReadPerMillion: 0.25, cacheWritePerMillion: 2.5)
        }
        return ModelRates(inputPerMillion: 2.0, outputPerMillion: 8.0, cacheReadPerMillion: 0.2, cacheWritePerMillion: 2.0)
    }

    static func estimateCostUSD(for record: AIUsageRecord) -> Double {
        if let explicit = record.explicitCostUSD {
            return max(0, explicit)
        }
        let r = rates(for: record.model)
        let input = Double(max(0, record.inputTokens)) * r.inputPerMillion / 1_000_000.0
        let output = Double(max(0, record.outputTokens)) * r.outputPerMillion / 1_000_000.0
        let cacheRead = Double(max(0, record.cacheReadTokens)) * r.cacheReadPerMillion / 1_000_000.0
        let cacheWrite = Double(max(0, record.cacheWriteTokens)) * r.cacheWritePerMillion / 1_000_000.0
        return input + output + cacheRead + cacheWrite
    }

    /// Parses Claude Code local JSONL lines (`~/.claude/projects/**/*.jsonl`), deduplicating streaming chunks by message ID.
    static func parseClaudeJSONL(_ text: String, fallbackDate: Date = Date()) -> [AIUsageRecord] {
        var deduped: [String: AIUsageRecord] = [:]
        var unkeyed: [AIUsageRecord] = []
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        for line in text.split(whereSeparator: \.isNewline) {
            guard line.contains("usage"),
                  let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            let message = obj["message"] as? [String: Any]
            guard let usage = (message?["usage"] as? [String: Any]) ?? (obj["usage"] as? [String: Any]) else {
                continue
            }
            let input = (usage["input_tokens"] as? Int) ?? 0
            let output = (usage["output_tokens"] as? Int) ?? 0
            let cacheRead = (usage["cache_read_input_tokens"] as? Int) ?? 0
            let cacheWrite = (usage["cache_creation_input_tokens"] as? Int) ?? 0
            guard input + output + cacheRead + cacheWrite > 0 else { continue }

            let model = (message?["model"] as? String) ?? (obj["model"] as? String) ?? "claude-sonnet"
            let tsString = obj["timestamp"] as? String
            let ts = tsString.flatMap { isoFrac.date(from: $0) ?? isoPlain.date(from: $0) } ?? fallbackDate

            let record = AIUsageRecord(
                provider: .claudeCode,
                model: model,
                timestamp: ts,
                inputTokens: input,
                outputTokens: output,
                cacheReadTokens: cacheRead,
                cacheWriteTokens: cacheWrite
            )

            let msgID = (message?["id"] as? String) ?? ""
            let reqID = (obj["requestId"] as? String) ?? ""
            let dedupeKey = !msgID.isEmpty ? "\(msgID)|\(reqID)" : (!reqID.isEmpty ? reqID : "")
            if dedupeKey.isEmpty {
                unkeyed.append(record)
            } else if let existing = deduped[dedupeKey] {
                if record.outputTokens >= existing.outputTokens {
                    deduped[dedupeKey] = record
                }
            } else {
                deduped[dedupeKey] = record
            }
        }
        return Array(deduped.values) + unkeyed
    }

    /// Parses Codex CLI local JSONL lines (`~/.codex/sessions/**/*.jsonl`).
    static func parseCodexJSONL(_ text: String, fallbackDate: Date = Date()) -> [AIUsageRecord] {
        var records: [AIUsageRecord] = []
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]
        var lastModel = "codex"

        for line in text.split(whereSeparator: \.isNewline) {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            if let m = obj["model"] as? String, !m.isEmpty {
                lastModel = m
            } else if let payload = obj["payload"] as? [String: Any], let m = payload["model"] as? String, !m.isEmpty {
                lastModel = m
            }

            let payload = obj["payload"] as? [String: Any]
            let info = payload?["info"] as? [String: Any]
            let usage = (info?["last_token_usage"] as? [String: Any])
                ?? (payload?["usage"] as? [String: Any])
                ?? (obj["usage"] as? [String: Any])
            guard let usage else { continue }

            let input = (usage["input_tokens"] as? Int) ?? 0
            let output = (usage["output_tokens"] as? Int) ?? 0
            let cached = (usage["cached_input_tokens"] as? Int) ?? 0
            guard input + output + cached > 0 else { continue }

            let tsString = obj["timestamp"] as? String
            let ts = tsString.flatMap { isoFrac.date(from: $0) ?? isoPlain.date(from: $0) } ?? fallbackDate

            records.append(AIUsageRecord(
                provider: .codexCLI,
                model: lastModel,
                timestamp: ts,
                inputTokens: max(0, input - cached),
                outputTokens: output,
                cacheReadTokens: cached,
                cacheWriteTokens: 0
            ))
        }
        return records
    }

    /// Aggregates records into today & 30-day totals plus per-provider breakdown.
    static func aggregate(
        records: [AIUsageRecord],
        now: Date = Date(),
        calendar: Calendar = .current,
        scannedFiles: Int = 0
    ) -> AIUsageSummary {
        let startOfToday = calendar.startOfDay(for: now)
        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: startOfToday) ?? startOfToday

        var todayTokens = 0
        var todayCost = 0.0
        var monthTokens = 0
        var monthCost = 0.0

        var providerMap: [AIProviderKind: (inTok: Int, outTok: Int, cacheTok: Int, cost: Double, count: Int)] = [:]

        for rec in records where rec.timestamp >= thirtyDaysAgo {
            let cost = estimateCostUSD(for: rec)
            let tokens = rec.totalTokens
            monthTokens += tokens
            monthCost += cost

            if rec.timestamp >= startOfToday {
                todayTokens += tokens
                todayCost += cost
            }

            var cur = providerMap[rec.provider] ?? (0, 0, 0, 0, 0)
            cur.inTok += rec.inputTokens
            cur.outTok += rec.outputTokens
            cur.cacheTok += rec.cacheReadTokens + rec.cacheWriteTokens
            cur.cost += cost
            cur.count += 1
            providerMap[rec.provider] = cur
        }

        let byProvider = providerMap
            .map { key, val in
                AIProviderUsage(
                    provider: key,
                    inputTokens: val.inTok,
                    outputTokens: val.outTok,
                    cacheTokens: val.cacheTok,
                    estimatedCostUSD: val.cost,
                    recordCount: val.count
                )
            }
            .sorted { $0.estimatedCostUSD > $1.estimatedCostUSD }

        return AIUsageSummary(
            todayTokens: todayTokens,
            todayCostUSD: todayCost,
            monthTokens: monthTokens,
            monthCostUSD: monthCost,
            byProvider: byProvider,
            scannedFiles: scannedFiles,
            updatedAt: now
        )
    }

    static func formatTokens(_ count: Int) -> String {
        let n = max(0, count)
        if n >= 1_000_000 {
            return String(format: "%.2fM", Double(n) / 1_000_000.0)
        } else if n >= 1_000 {
            return String(format: "%.1fK", Double(n) / 1_000.0)
        }
        return "\(n)"
    }

    static func formatUSD(_ amount: Double) -> String {
        String(format: "$%.2f", max(0, amount))
    }

    static func statusSummary(summary: AIUsageSummary, config: AIUsageConfig) -> String {
        guard config.isEnabled else { return "Off · reads local AI logs first" }
        if summary.updatedAt == nil { return "Enabled · waiting for first scan" }
        return "Today \(formatTokens(summary.todayTokens)) (\(formatUSD(summary.todayCostUSD))) · 30d \(formatUSD(summary.monthCostUSD))"
    }
}
