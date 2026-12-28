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

    @Test func damagedOrMissingFilesGiveNothing() throws {
        let root = try folder([AIUsageReader.claudeFile: "{", "a.jsonl": #"{"rate_limits""#])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(AIUsageReader.read(.claude, in: root) == nil && AIUsageReader.read(.codex, in: root) == nil)
        #expect(AIUsageReader.read(.codex, in: root.appending(path: "nada")) == nil)
    }
}
