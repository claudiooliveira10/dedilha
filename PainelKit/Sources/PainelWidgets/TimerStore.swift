import Foundation
import Observation

/// Contagem guardada como datas: continua certa depois de repouso ou de reabrir a app.
struct TimerRun: Codable, Equatable {
    /// `nil` = em pausa.
    var startedAt: Date?
    var banked: TimeInterval = 0
    /// Fim de cada fase, em segundos desde o início. Vazio = sem fim (cronómetro).
    var marks: [TimeInterval] = []

    func elapsed(at now: Date) -> TimeInterval {
        let t = banked + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
        return min(t, marks.last ?? .infinity)
    }
    func isFinished(at now: Date) -> Bool { marks.last.map { elapsed(at: now) >= $0 } ?? false }
    /// Fase atual; igual a `marks.count` quando acabou.
    func phase(at now: Date) -> Int {
        let t = elapsed(at: now)
        return marks.firstIndex { t < $0 } ?? marks.count
    }
}

@MainActor @Observable final class TimerStore {
    private(set) var runs: [String: TimerRun] = [:]
    @ObservationIgnored var onMark: () -> Void = {}
    @ObservationIgnored private var alarms: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "widgets.timers"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode([String: TimerRun].self, from: data) {
            runs = saved
            for id in saved.keys { schedule(id) }
        }
    }

    /// Começa, pausa ou retoma. Uma contagem acabada recomeça do zero.
    func toggle(_ id: String, marks: [TimeInterval], now: Date = .now) {
        var run = runs[id] ?? TimerRun(marks: marks)
        if run.isFinished(at: now) { run = TimerRun(marks: marks) }
        if run.startedAt == nil { run.startedAt = now } else { run.banked = run.elapsed(at: now); run.startedAt = nil }
        set(id, run)
    }

    func reset(_ id: String) { set(id, nil) }

    /// Salta para a fase seguinte, mantendo a contagem a correr ou em pausa.
    func skip(_ id: String, now: Date = .now) {
        guard var run = runs[id], run.phase(at: now) < run.marks.count else { return }
        run.banked = run.marks[run.phase(at: now)]
        if run.startedAt != nil { run.startedAt = run.banked >= run.marks.last! ? nil : now }
        set(id, run)
    }

    func keep(_ ids: Set<UUID>) {
        let valid = Set(ids.map(\.uuidString))
        for id in runs.keys where UUID(uuidString: id) != nil && !valid.contains(id) { set(id, nil) }
    }

    private func set(_ id: String, _ run: TimerRun?) {
        runs[id] = run
        if let data = try? JSONEncoder().encode(runs) { defaults.set(data, forKey: Self.key) }
        schedule(id)
    }

    /// Avisa no fim de cada fase, esteja ou não a página à vista. Se o aparelho dormiu e já passou da hora, não toca.
    private func schedule(_ id: String) {
        alarms.removeValue(forKey: id)?.cancel()
        guard let run = runs[id], let start = run.startedAt, !run.marks.isEmpty else { return }
        alarms[id] = Task { [weak self] in
            for mark in run.marks {
                let due = start.addingTimeInterval(mark - run.banked)
                guard due > .now else { continue }
                try? await Task.sleep(for: .seconds(due.timeIntervalSinceNow))
                guard !Task.isCancelled, let self else { return }
                if Date.now.timeIntervalSince(due) < 5 { onMark() }
            }
            guard !Task.isCancelled else { return }
            self?.finish(id)
        }
    }

    private func finish(_ id: String) {
        guard var run = runs[id], let end = run.marks.last else { return }
        run.banked = end; run.startedAt = nil
        set(id, run)
    }
}

/// Uma sessão: quatro períodos de foco, três pausas curtas e uma longa (o triplo). Depois pára.
struct PomodoroPlan {
    static let rounds = 4
    let marks: [TimeInterval]

    init(focus: TimeInterval, rest: TimeInterval) {
        var t = 0.0, all: [TimeInterval] = []
        for round in 1...Self.rounds {
            t += focus; all.append(t)
            t += round == Self.rounds ? rest * 3 : rest; all.append(t)
        }
        marks = all
    }

    static func isFocus(_ phase: Int) -> Bool { phase.isMultiple(of: 2) }
    static func round(_ phase: Int) -> Int { min(phase / 2 + 1, rounds) }
    static func isLongBreak(_ phase: Int) -> Bool { phase == rounds * 2 - 1 }
}
