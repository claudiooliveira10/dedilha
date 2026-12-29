import Foundation
import PainelModel
import Testing
@testable import PainelMacActions

@Suite struct AIUsageReaderTests {
    private func folder(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        for (name, text) in files {
            let file = root.appending(path: name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        return root
    }

    private func line(_ percent: Double, _ time: String, id: String = "codex") -> String {
        #"{"timestamp":"\#(time)","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"\#(id)","primary":{"used_percent":\#(percent),"window_minutes":300,"resets_at":1798315336},"secondary":{"used_percent":10.0,"window_minutes":10080,"resets_at":1798845111}}}}"#
    }

    @Test func codexUsesTheLatestReading() throws {
        let root = try folder([
            "2026/12/26/rollout-a.jsonl": [line(12, "2026-12-26T15:00:00.000Z"), line(47, "2026-12-26T16:38:02.535Z"), line(99, "2026-12-26T16:39:00.000Z", id: "outro"), #"{"timestamp":"x","payload":{}}"#].joined(separator: "\n"),
            "2026/12/27/rollout-b.jsonl": #"{"timestamp":"2026-12-27T10:00:00.000Z","payload":{"type":"token_count","rate_limits":null}}"#,
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let usage = try #require(AIUsageReader.read(.codex, in: root))
        #expect(usage.windows.map(\.used) == [0.47, 0.1] && usage.windows.map(\.minutes) == [300, 10_080])
        #expect(usage.windows[0].resetsAt == Date(timeIntervalSince1970: 1_798_315_336))
        #expect(abs(usage.readAt.timeIntervalSince1970 - 1_798_303_082.535) < 0.01)
    }

    @Test func claudeReadsWhatTheStatusLineWrote() throws {
        let root = try folder([AIUsageReader.claudeFile: #"{"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1798315336}}}"#])
        defer { try? FileManager.default.removeItem(at: root) }
        let usage = try #require(AIUsageReader.read(.claude, in: root))
        #expect(usage.windows == [.init(minutes: 300, used: 0.235, resetsAt: Date(timeIntervalSince1970: 1_798_315_336))])
    }

    @Test func claudeAnswerGivesPercentagesAndResets() throws {
        let now = Date(timeIntervalSince1970: 1_798_554_000) // 29-12-2026, 14:20 em Lisboa
        let usage = try #require(AIUsageReader.claudeAnswer("""
            Current session: 3% used · 51m of 5h · resets Dec 29 at 6:30pm (Europe/Lisbon)
            Current week (all models): 38% used · day 5 of 7 · resets Jan 2 at 11pm (Europe/Lisbon)
            Current week (Fable): 27% used · resets Dec 31 at 11pm (Europe/Lisbon)
            """, at: now))
        #expect(usage.windows.map(\.used) == [0.03, 0.38] && usage.readAt == now)
        #expect(usage.windows.map(\.resetsAt.timeIntervalSince1970) == [1_798_569_000, 1_798_930_800])
        let short = try #require(AIUsageReader.claudeAnswer("Current session: 0% used\nCurrent week (all models): 5% used · resets 12am (Europe/Lisbon)", at: now))
        #expect(short.windows.map(\.resetsAt.timeIntervalSince1970) == [1_798_572_000, 1_798_588_800])
    }

    @Test func oldOrStrangeAnswersAreIgnored() {
        #expect(AIUsageReader.claudeAnswer("Showing last-known usage\nCurrent session: 3% used · resets 6:30pm (Europe/Lisbon)", at: .now) == nil)
        #expect(AIUsageReader.claudeAnswer("Usage: 0 input, 0 output", at: .now) == nil && AIUsageReader.codexAnswer("", at: .now) == nil)
        #expect(AIUsageReader.codexAnswer(#"{"id":2,"error":{"code":-32600}}"#, at: .now) == nil)
    }

    @Test func codexAnswerIsFoundAmongOtherLines() throws {
        let usage = try #require(AIUsageReader.codexAnswer("""
            {"id":1,"result":{"userAgent":"x"}}
            {"id":2,"result":{"rateLimits":{"primary":{"usedPercent":8,"windowDurationMins":300,"resetsAt":1798572089},"secondary":{"usedPercent":2,"windowDurationMins":10080,"resetsAt":1799131425}}}}
            """, at: .now))
        #expect(usage.windows.map(\.used) == [0.08, 0.02] && usage.windows.map(\.minutes) == [300, 10_080])
    }

    @Test func damagedOrMissingFilesGiveNothing() throws {
        let root = try folder([AIUsageReader.claudeFile: "{", "a.jsonl": #"{"rate_limits""#])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(AIUsageReader.read(.claude, in: root) == nil && AIUsageReader.read(.codex, in: root) == nil)
        #expect(AIUsageReader.read(.codex, in: root.appending(path: "nada")) == nil)
    }
}
