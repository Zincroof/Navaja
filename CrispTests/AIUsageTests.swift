import Foundation
import XCTest

final class AIUsageTests: XCTestCase {
    func testParseClaudeJSONL() {
        let jsonl = """
        {"type":"user","timestamp":"2026-12-28T10:00:00.000Z","message":{"role":"user","content":"hi"}}
        {"type":"assistant","requestId":"req_1","timestamp":"2026-12-28T10:00:04.000Z","message":{"id":"msg_1","model":"claude-sonnet-4-6","usage":{"input_tokens":1000,"output_tokens":100,"cache_read_input_tokens":2000,"cache_creation_input_tokens":250}}}
        {"type":"assistant","requestId":"req_1","timestamp":"2026-12-28T10:00:05.500Z","message":{"id":"msg_1","model":"claude-sonnet-4-6","usage":{"input_tokens":1000,"output_tokens":500,"cache_read_input_tokens":2000,"cache_creation_input_tokens":250}}}
        not json at all
        """
        let records = AIUsageCore.parseClaudeJSONL(jsonl)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].provider, .claudeCode)
        XCTAssertEqual(records[0].model, "claude-sonnet-4-6")
        XCTAssertEqual(records[0].inputTokens, 1000)
        XCTAssertEqual(records[0].outputTokens, 500)
        XCTAssertEqual(records[0].cacheReadTokens, 2000)
        XCTAssertEqual(records[0].cacheWriteTokens, 250)
    }

    func testParseCodexJSONL() {
        let jsonl = """
        {"timestamp":"2026-12-28T11:00:00Z","payload":{"model":"gpt-6-luna"}}
        {"timestamp":"2026-12-28T11:01:00Z","payload":{"info":{"last_token_usage":{"input_tokens":4000,"cached_input_tokens":1500,"output_tokens":600}}}}
        """
        let records = AIUsageCore.parseCodexJSONL(jsonl)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].provider, .codexCLI)
        XCTAssertEqual(records[0].model, "gpt-6-luna")
        XCTAssertEqual(records[0].inputTokens, 2500)
        XCTAssertEqual(records[0].cacheReadTokens, 1500)
        XCTAssertEqual(records[0].outputTokens, 600)
    }

    func testAggregateBucketsTodayAndThirtyDays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 1_798_480_800) // 2026-12-28T18:00:00Z
        let fiveDaysAgo = cal.date(byAdding: .day, value: -5, to: now)!
        let fortyDaysAgo = cal.date(byAdding: .day, value: -40, to: now)!

        let records = [
            AIUsageRecord(provider: .claudeCode, model: "claude-opus-4", timestamp: now, inputTokens: 100_000, outputTokens: 10_000, cacheReadTokens: 0, cacheWriteTokens: 0),
            AIUsageRecord(provider: .codexCLI, model: "gpt-6-luna", timestamp: fiveDaysAgo, inputTokens: 500_000, outputTokens: 100_000, cacheReadTokens: 0, cacheWriteTokens: 0),
            AIUsageRecord(provider: .openAIAPI, model: "openai-org-billing", timestamp: fiveDaysAgo, inputTokens: 0, outputTokens: 0, cacheReadTokens: 0, cacheWriteTokens: 0, explicitCostUSD: 12.50),
            AIUsageRecord(provider: .claudeCode, model: "claude-opus-4", timestamp: fortyDaysAgo, inputTokens: 999_999, outputTokens: 999_999, cacheReadTokens: 0, cacheWriteTokens: 0)
        ]

        let summary = AIUsageCore.aggregate(records: records, now: now, calendar: cal, scannedFiles: 3)
        XCTAssertEqual(summary.todayTokens, 110_000)
        XCTAssertEqual(summary.monthTokens, 710_000)
        XCTAssertEqual(summary.byProvider.count, 3)
        XCTAssertEqual(summary.scannedFiles, 3)
        XCTAssertGreaterThan(summary.monthCostUSD, 14.5)
        XCTAssertGreaterThan(summary.todayCostUSD, 2.0)
        XCTAssertEqual(AIUsageCore.formatTokens(1_250_000), "1.25M")
        XCTAssertEqual(AIUsageCore.formatTokens(42_500), "42.5K")
        XCTAssertEqual(AIUsageCore.formatUSD(3.5), "$3.50")
    }
}
