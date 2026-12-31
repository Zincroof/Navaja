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

    func testPricing() throws {
        XCTAssertEqual(AIUsageCore.rates(for: "claude-opus-5-5-20261001")?.inputPerMillion, 4)
        XCTAssertEqual(AIUsageCore.rates(for: "claude-opus-4-20250514")?.inputPerMillion, 15)
        XCTAssertEqual(AIUsageCore.rates(for: "claude-fable-5.2[1m]")?.cacheWrite1hPerMillion, 16)
        XCTAssertEqual(AIUsageCore.rates(for: "gpt-5.4-mini-2026-03-05")?.outputPerMillion, 4.5)
        XCTAssertNil(AIUsageCore.rates(for: "claude-opus-9"))
        XCTAssertNil(AIUsageCore.rates(for: "codex"))
        XCTAssertEqual(AIUsageCore.rates(for: "claude-haiku-5-5", promptTokens: 100_000)?.inputPerMillion, 0.10)
        XCTAssertEqual(AIUsageCore.rates(for: "claude-haiku-5-5", promptTokens: 100_001)?.inputPerMillion, 0.50)
        XCTAssertEqual(AIUsageCore.rates(for: "claude-opus-5", isFast: true)?.outputPerMillion, 50)
        XCTAssertEqual(AIUsageCore.rates(for: "claude-sonnet-5", isFast: true)?.outputPerMillion, 10)
        let record = AIUsageRecord(provider: .claudeCode, model: "claude-opus-5", timestamp: Date(), inputTokens: 0, outputTokens: 0, cacheReadTokens: 0, cacheWriteTokens: 1_000_000, cacheWrite1hTokens: 1_000_000)
        XCTAssertEqual(try XCTUnwrap(AIUsageCore.estimateCostUSD(for: record)), 16.25, accuracy: 0.0001)
    }

    func testUnknownModelCountsTokensWithoutCost() {
        let records = [AIUsageRecord(provider: .claudeCode, model: "mystery-1", timestamp: Date(), inputTokens: 10, outputTokens: 5, cacheReadTokens: 0, cacheWriteTokens: 0)]
        let summary = AIUsageCore.aggregate(records: records)
        XCTAssertEqual(summary.monthTokens, 15)
        XCTAssertEqual(summary.monthCostUSD, 0)
        XCTAssertEqual(summary.unknownModels, ["mystery-1"])
        XCTAssertEqual(summary.byProvider.first?.hasKnownCost, false)
    }

    func testDeduplicatesAcrossFiles() {
        func file(_ output: Int) -> [AIUsageRecord] {
            AIUsageCore.parseClaudeJSONL("""
            {"requestId":"r","message":{"id":"m","model":"claude-opus-5","usage":{"input_tokens":10,"output_tokens":\(output)}}}
            """)
        }
        let summary = AIUsageCore.aggregate(records: file(7) + file(3))
        XCTAssertEqual(summary.monthTokens, 17)
    }

    func testIterationsAndSynthetic() {
        let records = AIUsageCore.parseClaudeJSONL("""
        {"message":{"id":"a","model":"claude-opus-5","usage":{"input_tokens":0,"output_tokens":0,"speed":"fast","iterations":[{"input_tokens":1,"output_tokens":2,"cache_read_input_tokens":3,"cache_creation_input_tokens":9,"cache_creation":{"ephemeral_5m_input_tokens":4,"ephemeral_1h_input_tokens":5}},{"input_tokens":10,"output_tokens":20}]}}}
        {"message":{"id":"b","model":"<synthetic>","usage":{"input_tokens":5,"output_tokens":5}}}
        """)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.inputTokens, 11)
        XCTAssertEqual(records.first?.outputTokens, 22)
        XCTAssertEqual(records.first?.cacheReadTokens, 3)
        XCTAssertEqual(records.first?.cacheWriteTokens, 4)
        XCTAssertEqual(records.first?.cacheWrite1hTokens, 5)
        XCTAssertEqual(records.first?.isFast, true)
    }

    func testCodexSkipsRepeatedTotals() {
        let event = """
        {"payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"output_tokens":10},"last_token_usage":{"input_tokens":100,"cached_input_tokens":40,"cache_write_input_tokens":20,"output_tokens":10}}}}
        """
        let records = AIUsageCore.parseCodexJSONL(event + "\n" + event + "\n")
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.inputTokens, 40)
        XCTAssertEqual(records.first?.cacheWriteTokens, 20)
    }

    func testLineSplitterAcrossChunksAndLongLines() {
        var splitter = AIUsageLineSplitter()
        splitter.maxLineBytes = 8
        var lines: [String] = []
        for chunk in ["ab", "c\nde\n0123456", "789\nf\ng", "h"] {
            splitter.feed(Data(chunk.utf8)) { lines.append(String(decoding: $0, as: UTF8.self)) }
        }
        XCTAssertEqual(lines, ["abc", "de", "f"])
        XCTAssertEqual(String(decoding: splitter.remainder, as: UTF8.self), "gh")
        XCTAssertEqual(splitter.completeBytes, 20)
    }

    func testFileScanResumesAfterAppend() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        func line(_ id: String) -> String {
            #"{"message":{"id":"\#(id)","model":"claude-opus-5","usage":{"input_tokens":1,"output_tokens":1}}}"#
        }
        func scan(_ text: String, _ previous: AIUsageFileScan?) throws -> AIUsageFileScan {
            try Data(text.utf8).write(to: url)
            return try XCTUnwrap(AIUsageFileScan.read(url, provider: .claudeCode, size: text.utf8.count, modified: Date(), previous: previous, chunkBytes: 7))
        }
        let first = try scan(line("a") + "\n" + line("b"), nil)
        XCTAssertEqual(first.records.count, 2)
        let second = try scan(line("a") + "\n" + line("b") + "\n" + line("c") + "\n", first)
        XCTAssertEqual(second.records.count, 3)
    }
}
