import Foundation
import PainelModel
import Testing

@Suite struct AIUsageTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func window(_ used: Double, hoursLeft: Double) -> AIUsage.Window { .init(minutes: 300, used: used, resetsAt: now.addingTimeInterval(hoursLeft * 3600)) }

    @Test func estimatesWhenTheLimitIsReached() throws {
        // 3 h passadas, 75% gasto: 25% por hora, falta 1 h; renova-se em 2 h.
        let date = try #require(window(0.75, hoursLeft: 2).limitDate(readAt: now, now: now))
        #expect(abs(date.timeIntervalSince(now) - 3600) < 1)
    }

    @Test func noEstimateWhenItWouldMislead() {
        #expect(window(0.4, hoursLeft: 2).limitDate(readAt: now, now: now) == nil, "renova-se antes")
        #expect(window(0.3, hoursLeft: 4.9).limitDate(readAt: now, now: now) == nil, "ainda passou pouco tempo")
        #expect(window(0.02, hoursLeft: 4).limitDate(readAt: now, now: now) == nil, "ainda há pouco uso")
        #expect(window(1, hoursLeft: 2).limitDate(readAt: now, now: now) == nil, "já se chegou ao limite")
        #expect(window(0.75, hoursLeft: 2).limitDate(readAt: now, now: now.addingTimeInterval(5400)) == nil, "leitura antiga")
    }

    @Test func usageIsZeroAfterTheReset() {
        #expect(window(0.8, hoursLeft: 1).used(at: now) == 0.8)
        #expect(window(0.8, hoursLeft: 1).used(at: now.addingTimeInterval(3600)) == 0)
    }

    @Test func stateFromAnOlderVersionStillReads() throws {
        #expect(try JSONDecoder().decode(MacState.self, from: Data(#"{"keepsAwake":false}"#.utf8)).aiUsage == nil)
    }
}
