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
    /// `cacheWriteTokens` are the 5-minute writes; the 1-hour ones cost more.
    var cacheWrite1hTokens: Int = 0
    var isFast: Bool = false
    /// Message and request IDs, so copies in resumed or forked sessions count once.
    var dedupeKey: String? = nil

    var totalTokens: Int {
        inputTokens + outputTokens + cacheReadTokens + cacheWriteTokens + cacheWrite1hTokens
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
    var hasKnownCost: Bool = true

    var totalTokens: Int { inputTokens + outputTokens + cacheTokens }
}

struct AIUsageSummary: Equatable, Sendable {
    var todayTokens: Int = 0
    var todayCostUSD: Double = 0
    var monthTokens: Int = 0
    var monthCostUSD: Double = 0
    var byProvider: [AIProviderUsage] = []
    var scannedFiles: Int = 0
    var unknownModels: [String] = []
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
    /// USD per 1M tokens at API list prices, December 2026.
    struct ModelRates: Equatable, Sendable {
        let inputPerMillion: Double
        let outputPerMillion: Double
        let cacheReadPerMillion: Double
        let cacheWritePerMillion: Double
        let cacheWrite1hPerMillion: Double
    }

    private static func claude(_ input: Double, _ write5m: Double, _ write1h: Double, _ read: Double, _ output: Double) -> ModelRates {
        ModelRates(inputPerMillion: input, outputPerMillion: output, cacheReadPerMillion: read, cacheWritePerMillion: write5m, cacheWrite1hPerMillion: write1h)
    }

    // No separate write price is published for these, so writes are billed as input.
    private static func openAI(_ input: Double, _ cached: Double, _ output: Double) -> ModelRates {
        claude(input, input, input, cached, output)
    }

    private static let priceList: [String: ModelRates] = {
        var list: [String: ModelRates] = [:]
        func add(_ names: [String], _ rates: ModelRates) { for name in names { list[name] = rates } }
        add(["fable-5-2", "mythos-5-2"], claude(8, 10, 16, 0.20, 40))
        add(["fable-5-1", "mythos-5-1"], claude(10, 12.5, 20, 0.25, 50))
        add(["fable-5", "mythos-5"], claude(10, 12.5, 20, 1, 50))
        add(["opus-5-6", "opus-5-5"], claude(4, 5, 8, 0.20, 20))
        add(["opus-5", "opus-4-5", "opus-4-6", "opus-4-7", "opus-4-8"], claude(5, 6.25, 10, 0.50, 25))
        add(["opus-4-1", "opus-4", "opus-4-0"], claude(15, 18.75, 30, 1.50, 75))
        add(["sonnet-5-6", "sonnet-5-5"], claude(2, 2.5, 4, 0.10, 10))
        add(["sonnet-5"], claude(2, 2.5, 4, 0.20, 10))
        add(["sonnet-4"] + (0...9).map { "sonnet-4-\($0)" }, claude(3, 3.75, 6, 0.30, 15))
        add(["haiku-5-5"], claude(0.10, 0.125, 0.20, 0.01, 0.50))
        add(["haiku-4-5"], claude(1, 1.25, 2, 0.10, 5))
        add(["gpt-6-3-astra", "gpt-6-2-astra"], openAI(8, 0.40, 40))
        add(["gpt-6-astra"], openAI(10, 1, 50))
        add(["gpt-6-2-sol", "gpt-6-1-sol"], openAI(2, 0.10, 10))
        add(["gpt-6-sol"], openAI(2, 0.20, 10))
        add(["gpt-6-1-terra"], openAI(1, 0.05, 5))
        add(["gpt-6-luna"], openAI(0.10, 0.01, 0.50))
        add(["gpt-5-6-sol"], openAI(5, 0.5, 30))
        add(["gpt-5-6-terra"], openAI(2, 0.2, 12))
        add(["gpt-5-6-luna"], openAI(0.2, 0.02, 1.2))
        add(["gpt-5-5"], openAI(5, 0.5, 30))
        add(["gpt-5-4"], openAI(2.5, 0.25, 15))
        add(["gpt-5-4-mini"], openAI(0.75, 0.075, 4.5))
        add(["gpt-5-4-nano"], openAI(0.2, 0.02, 1.25))
        add(["gpt-5-3-codex", "gpt-5-2"], openAI(1.75, 0.175, 14))
        add(["gpt-5-1"], openAI(1.25, 0.125, 10))
        add(["gpt-4-1"], openAI(2, 0.5, 8))
        add(["gpt-4-1-mini"], openAI(0.4, 0.1, 1.6))
        add(["gpt-4o"], openAI(2.5, 1.25, 10))
        add(["gpt-4o-mini"], openAI(0.15, 0.075, 0.6))
        return list
    }()

    /// The price list name for a model ID: no vendor prefix, date or context suffix.
    static func modelKey(_ model: String) -> String {
        var name = model.lowercased().replacingOccurrences(of: ".", with: "-")
        if let slash = name.lastIndex(of: "/") { name = String(name[name.index(after: slash)...]) }
        if let prefix = name.range(of: "claude-") { name = String(name[prefix.upperBound...]) }
        return name.replacingOccurrences(of: #"(\[[^\]]*\]|-latest|[-@]\d{8}|-\d{4}-\d{2}-\d{2})+$"#, with: "", options: .regularExpression)
    }

    /// Nil for a model with no known price. `promptTokens` is the whole input, cache included.
    static func rates(for model: String, promptTokens: Int = 0, isFast: Bool = false) -> ModelRates? {
        let key = modelKey(model)
        guard var r = priceList[key] else { return nil }
        if key == "haiku-5-5", promptTokens > 100_000 { r = claude(0.50, 0.625, 1, 0.05, 2.50) }
        if isFast, key == "fable-5-2" || key == "opus-5" || key.hasPrefix("opus-5-") {
            r = claude(r.inputPerMillion * 2, r.cacheWritePerMillion * 2, r.cacheWrite1hPerMillion * 2, r.cacheReadPerMillion * 2, r.outputPerMillion * 2)
        }
        return r
    }

    /// Nil when the model has no known price.
    static func estimateCostUSD(for record: AIUsageRecord) -> Double? {
        if let explicit = record.explicitCostUSD {
            return max(0, explicit)
        }
        let prompt = record.inputTokens + record.cacheReadTokens + record.cacheWriteTokens + record.cacheWrite1hTokens
        guard let r = rates(for: record.model, promptTokens: prompt, isFast: record.isFast) else { return nil }
        let input = Double(max(0, record.inputTokens)) * r.inputPerMillion
        let output = Double(max(0, record.outputTokens)) * r.outputPerMillion
        let cacheRead = Double(max(0, record.cacheReadTokens)) * r.cacheReadPerMillion
        let cacheWrite = Double(max(0, record.cacheWriteTokens)) * r.cacheWritePerMillion
        let cacheWrite1h = Double(max(0, record.cacheWrite1hTokens)) * r.cacheWrite1hPerMillion
        return (input + output + cacheRead + cacheWrite + cacheWrite1h) / 1_000_000.0
    }

    /// Parses Claude Code local JSONL lines (`~/.claude/projects/**/*.jsonl`), deduplicating streaming chunks by message ID.
    static func parseClaudeJSONL(_ text: String, fallbackDate: Date = Date()) -> [AIUsageRecord] {
        parse(text, provider: .claudeCode, fallbackDate: fallbackDate)
    }

    /// Parses Codex CLI local JSONL lines (`~/.codex/sessions/**/*.jsonl`).
    static func parseCodexJSONL(_ text: String, fallbackDate: Date = Date()) -> [AIUsageRecord] {
        parse(text, provider: .codexCLI, fallbackDate: fallbackDate)
    }

    private static func parse(_ text: String, provider: AIProviderKind, fallbackDate: Date) -> [AIUsageRecord] {
        var parser = AIUsageLogParser(provider: provider, fallbackDate: fallbackDate)
        var splitter = AIUsageLineSplitter()
        splitter.feed(Data(text.utf8)) { parser.consume($0) }
        splitter.remainder.withUnsafeBytes { parser.consume($0) }
        return parser.records
    }

    /// Keeps one record per message and request, the one with the most output.
    static func deduplicate(_ records: [AIUsageRecord]) -> [AIUsageRecord] {
        var keyed: [String: AIUsageRecord] = [:]
        var result: [AIUsageRecord] = []
        for record in records {
            guard let key = record.dedupeKey else { result.append(record); continue }
            if let existing = keyed[key], existing.outputTokens > record.outputTokens { continue }
            keyed[key] = record
        }
        result.append(contentsOf: keyed.values)
        return result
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

        var providerMap: [AIProviderKind: (inTok: Int, outTok: Int, cacheTok: Int, cost: Double, count: Int, priced: Int)] = [:]
        var unknown = Set<String>()

        for rec in deduplicate(records) where rec.timestamp >= thirtyDaysAgo {
            let known = estimateCostUSD(for: rec)
            if known == nil { unknown.insert(rec.model) }
            let cost = known ?? 0
            let tokens = rec.totalTokens
            monthTokens += tokens
            monthCost += cost

            if rec.timestamp >= startOfToday {
                todayTokens += tokens
                todayCost += cost
            }

            var cur = providerMap[rec.provider] ?? (0, 0, 0, 0, 0, 0)
            cur.inTok += rec.inputTokens
            cur.outTok += rec.outputTokens
            cur.cacheTok += rec.cacheReadTokens + rec.cacheWriteTokens + rec.cacheWrite1hTokens
            if known != nil { cur.priced += 1 }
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
                    recordCount: val.count,
                    hasKnownCost: val.priced > 0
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
            unknownModels: unknown.sorted(),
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

/// Splits a log read in chunks into lines. A line longer than `maxLineBytes` is skipped.
struct AIUsageLineSplitter {
    var maxLineBytes = 32 * 1024 * 1024
    /// An unfinished last line.
    private(set) var remainder = Data()
    private var tailBytes = 0
    private var totalBytes = 0
    private var isSkipping = false

    /// Bytes up to and including the last newline.
    var completeBytes: Int { totalBytes - tailBytes }

    mutating func feed(_ chunk: Data, line: (UnsafeRawBufferPointer) -> Void) {
        chunk.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let base = buffer.baseAddress else { return }
            totalBytes += buffer.count
            var start = 0
            while start < buffer.count, let hit = memchr(base + start, 0x0A, buffer.count - start) {
                let end = base.distance(to: UnsafeRawPointer(hit))
                let piece = UnsafeRawBufferPointer(rebasing: buffer[start..<end])
                if isSkipping || remainder.count + piece.count > maxLineBytes {
                    isSkipping = false
                } else if remainder.isEmpty {
                    line(piece)
                } else {
                    remainder.append(contentsOf: piece)
                    remainder.withUnsafeBytes { line($0) }
                }
                remainder = Data()
                tailBytes = 0
                start = end + 1
            }
            let rest = buffer.count - start
            tailBytes += rest
            if isSkipping || remainder.count + rest > maxLineBytes {
                isSkipping = true
                remainder = Data()
            } else if rest > 0 {
                remainder.append(contentsOf: UnsafeRawBufferPointer(rebasing: buffer[start...]))
            }
        }
    }
}

/// Reads usage out of one log, a line at a time.
struct AIUsageLogParser: Sendable {
    let provider: AIProviderKind
    let fallbackDate: Date
    private var keyed: [String: AIUsageRecord] = [:]
    private var unkeyed: [AIUsageRecord] = []
    private var lastModel = "codex"
    private var lastTotal: [Int]?

    init(provider: AIProviderKind, fallbackDate: Date) {
        self.provider = provider
        self.fallbackDate = fallbackDate
    }

    var records: [AIUsageRecord] { Array(keyed.values) + unkeyed }

    /// The same position in the log, without the records so far.
    func emptied() -> AIUsageLogParser {
        var copy = self
        copy.keyed = [:]
        copy.unkeyed = []
        return copy
    }

    mutating func consume(_ line: UnsafeRawBufferPointer) {
        // Most of a log is conversation text, so look at the bytes before decoding anything.
        let wanted: [StaticString] = provider == .codexCLI
            ? ["\"token_count\"", "_token_usage\"", "\"model\"", "\"usage\""]
            : ["\"usage\""]
        guard let base = line.baseAddress,
              wanted.contains(where: { memmem(base, line.count, $0.utf8Start, $0.utf8CodeUnitCount) != nil }),
              let obj = (try? JSONSerialization.jsonObject(with: Data(bytes: base, count: line.count))) as? [String: Any] else {
            return
        }
        if provider == .codexCLI { consumeCodex(obj) } else { consumeClaude(obj) }
    }

    private func date(_ value: Any?) -> Date {
        guard let text = value as? String else { return fallbackDate }
        return (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle()))
            ?? fallbackDate
    }

    private static func count(_ dict: [String: Any]?, _ key: String) -> Int {
        min(max((dict?[key] as? Int) ?? 0, 0), 1_000_000_000_000)
    }

    private static func claudeCounts(_ usage: [String: Any]) -> (input: Int, output: Int, read: Int, write5m: Int, write1h: Int) {
        let split = usage["cache_creation"] as? [String: Any]
        let write1h = count(split, "ephemeral_1h_input_tokens")
        let total = max(count(usage, "cache_creation_input_tokens"), count(split, "ephemeral_5m_input_tokens") + write1h)
        return (count(usage, "input_tokens"), count(usage, "output_tokens"), count(usage, "cache_read_input_tokens"), total - write1h, write1h)
    }

    private mutating func consumeClaude(_ obj: [String: Any]) {
        let message = obj["message"] as? [String: Any]
        guard let usage = (message?["usage"] as? [String: Any]) ?? (obj["usage"] as? [String: Any]) else { return }
        let model = (message?["model"] as? String) ?? (obj["model"] as? String) ?? "unknown"
        guard model != "<synthetic>" else { return }

        var c = Self.claudeCounts(usage)
        if c.input + c.output + c.read + c.write5m + c.write1h == 0, let iterations = usage["iterations"] as? [[String: Any]] {
            for item in iterations.map(Self.claudeCounts) {
                c = (c.input + item.input, c.output + item.output, c.read + item.read, c.write5m + item.write5m, c.write1h + item.write1h)
            }
        }
        guard c.input + c.output + c.read + c.write5m + c.write1h > 0 else { return }

        let msgID = (message?["id"] as? String) ?? ""
        let reqID = (obj["requestId"] as? String) ?? ""
        let key = !msgID.isEmpty ? "\(msgID)|\(reqID)" : (!reqID.isEmpty ? reqID : nil)
        let record = AIUsageRecord(
            provider: .claudeCode, model: model, timestamp: date(obj["timestamp"]),
            inputTokens: c.input, outputTokens: c.output, cacheReadTokens: c.read, cacheWriteTokens: c.write5m,
            cacheWrite1hTokens: c.write1h, isFast: (usage["speed"] as? String) == "fast", dedupeKey: key
        )
        guard let key else { unkeyed.append(record); return }
        if let existing = keyed[key], existing.outputTokens > record.outputTokens { return }
        keyed[key] = record
    }

    private mutating func consumeCodex(_ obj: [String: Any]) {
        let payload = obj["payload"] as? [String: Any]
        if let m = (obj["model"] as? String) ?? (payload?["model"] as? String), !m.isEmpty { lastModel = m }

        let info = payload?["info"] as? [String: Any]
        // Codex repeats a token_count event when nothing new was used.
        if let total = info?["total_token_usage"] as? [String: Any] {
            let totals = ["input_tokens", "cached_input_tokens", "cache_write_input_tokens", "output_tokens", "total_tokens"]
                .map { Self.count(total, $0) }
            guard totals != lastTotal else { return }
            lastTotal = totals
        }
        guard let usage = (info?["last_token_usage"] as? [String: Any])
                ?? (payload?["usage"] as? [String: Any])
                ?? (obj["usage"] as? [String: Any]) else { return }

        let input = Self.count(usage, "input_tokens")
        let output = Self.count(usage, "output_tokens")
        let cached = Self.count(usage, "cached_input_tokens")
        let written = Self.count(usage, "cache_write_input_tokens")
        guard input + output + cached + written > 0 else { return }

        unkeyed.append(AIUsageRecord(
            provider: .codexCLI, model: lastModel, timestamp: date(obj["timestamp"]),
            inputTokens: max(0, input - cached - written), outputTokens: output,
            cacheReadTokens: cached, cacheWriteTokens: written
        ))
    }
}

/// What was read from one log, so the next scan only reads what was added.
struct AIUsageFileScan: Sendable {
    let size: Int
    let modified: Date
    private let offset: Int
    /// The bytes just before `offset`, to tell an appended file from a rewritten one.
    private let marker: Data
    private let parser: AIUsageLogParser
    private let unfinished: [AIUsageRecord]

    var records: [AIUsageRecord] { parser.records + unfinished }

    /// Reads `url` in chunks, going on from `previous` if the file only grew. Nil if cancelled.
    static func read(
        _ url: URL, provider: AIProviderKind, size: Int, modified: Date,
        previous: AIUsageFileScan? = nil, chunkBytes: Int = 1 << 20
    ) throws -> AIUsageFileScan? {
        if let previous, previous.size == size, previous.modified == modified { return previous }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var parser = AIUsageLogParser(provider: provider, fallbackDate: modified)
        var start = 0
        if let previous, size > previous.size, previous.offset > 0 {
            try handle.seek(toOffset: UInt64(previous.offset - previous.marker.count))
            if try handle.read(upToCount: previous.marker.count) == previous.marker {
                parser = previous.parser
                start = previous.offset
            }
        }
        try handle.seek(toOffset: UInt64(start))

        var splitter = AIUsageLineSplitter()
        var left = size - start
        while left > 0 {
            if Task.isCancelled { return nil }
            let more = try autoreleasepool {
                guard let chunk = try handle.read(upToCount: min(chunkBytes, left)), !chunk.isEmpty else { return false }
                left -= chunk.count
                splitter.feed(chunk) { line in autoreleasepool { parser.consume(line) } }
                return true
            }
            if !more { break }
        }

        var tail = parser.emptied()
        splitter.remainder.withUnsafeBytes { tail.consume($0) }
        let offset = start + splitter.completeBytes
        try handle.seek(toOffset: UInt64(max(0, offset - 64)))
        let marker = offset > 0 ? (try handle.read(upToCount: min(offset, 64)) ?? Data()) : Data()
        return AIUsageFileScan(size: size, modified: modified, offset: offset, marker: marker, parser: parser, unfinished: tail.records)
    }
}
