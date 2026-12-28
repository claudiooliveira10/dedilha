import EventKit
import Observation
import SwiftUI

/// Um compromisso ou lembrete, já sem ligação ao EventKit.
struct AgendaItem: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    /// `nil`: lembrete sem data.
    var start: Date?
    var end: Date?
    /// Sem hora marcada: vale o dia inteiro.
    var isAllDay = false
    var place: String?
    var tint: Color?
}

enum AgendaAccess: Equatable { case unknown, allowed, refused }

/// Calendário e lembretes deste aparelho, só de leitura. Nada daqui passa para o outro aparelho nem fica guardado pela app.
@MainActor @Observable final class AgendaStore {
    static let days = 7

    private(set) var events: [AgendaItem]?
    private(set) var reminders: [AgendaItem]?
    private(set) var eventAccess = access(.event)
    private(set) var reminderAccess = access(.reminder)

    @ObservationIgnored private let store = EKEventStore()

    func access(reminders: Bool) -> AgendaAccess { reminders ? reminderAccess : eventAccess }
    func items(reminders: Bool) -> [AgendaItem]? { reminders ? self.reminders : events }

    /// Pergunta ao sistema; só por toque da pessoa.
    func ask(reminders: Bool) async {
        _ = try? await reminders ? store.requestFullAccessToReminders() : store.requestFullAccessToEvents()
        store.reset()
        await refresh(reminders: reminders)
    }

    /// Mantém os dados em dia enquanto o widget está à vista: a janela de dias avança e a permissão pode mudar nas Definições.
    func follow(reminders: Bool) async {
        repeat { await refresh(reminders: reminders) } while (try? await Task.sleep(for: .seconds(60))) != nil
    }

    /// Alterações feitas noutras apps ou chegadas da conta.
    func watch(reminders: Bool) async {
        for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in () }) { await refresh(reminders: reminders) }
    }

    func refresh(reminders: Bool) async {
        if reminders {
            set(\.reminderAccess, Self.access(.reminder))
            set(\.reminders, reminderAccess == .allowed ? await loadReminders() : nil)
        } else {
            set(\.eventAccess, Self.access(.event))
            set(\.events, eventAccess == .allowed ? loadEvents() : nil)
        }
    }

    /// Só escreve quando muda, para não redesenhar o painel a cada minuto.
    private func set<T: Equatable>(_ path: ReferenceWritableKeyPath<AgendaStore, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    private static func access(_ type: EKEntityType) -> AgendaAccess {
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess: .allowed
        case .notDetermined: .unknown
        default: .refused
        }
    }

    private func loadEvents() -> [AgendaItem] {
        let today = Calendar.current.startOfDay(for: .now)
        guard let end = Calendar.current.date(byAdding: .day, value: Self.days, to: today) else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: nil))
            .filter { $0.status != .canceled && !$0.isDeclined }
            .map {
                AgendaItem(id: "\($0.calendarItemIdentifier)-\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "", start: $0.startDate, end: $0.endDate,
                           isAllDay: $0.isAllDay, place: $0.location?.split(separator: "\n").first.map(String.init), tint: $0.calendar?.cgColor.map { Color(cgColor: $0) })
            }
    }

    private func loadReminders() async -> [AgendaItem] {
        let pending = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        // O EventKit responde noutra fila: o fecho não pode ficar preso ao ator principal.
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: pending) { @Sendable found in continuation.resume(returning: (found ?? []).map(Self.item)) }
        }
    }

    private nonisolated static func item(_ reminder: EKReminder) -> AgendaItem {
        let due = reminder.dueDateComponents
        return AgendaItem(id: reminder.calendarItemIdentifier, title: reminder.title ?? "", start: due.flatMap { Calendar.current.date(from: $0) },
                          isAllDay: due?.hour == nil, tint: reminder.calendar?.cgColor.map { Color(cgColor: $0) })
    }
}

private extension EKEvent {
    var isDeclined: Bool { attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false }
}

enum Agenda {
    struct Day: Equatable, Identifiable {
        /// `nil`: lembretes sem data.
        var date: Date?
        var items: [AgendaItem]
        var id: TimeInterval { date?.timeIntervalSince1970 ?? .infinity }
    }

    /// O que ainda interessa, por dia. Compromissos acabados saem; os que vêm de trás e os lembretes em atraso ficam em hoje.
    static func plan(_ items: [AgendaItem], now: Date, calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: now)
        let days = Dictionary(grouping: items.filter { ($0.end ?? .distantFuture) > now }) { $0.start.map { max(calendar.startOfDay(for: $0), today) } }
        return days.map { Day(date: $0, items: $1.sorted(by: isBefore)) }.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    private static func isBefore(_ a: AgendaItem, _ b: AgendaItem) -> Bool {
        if a.isAllDay != b.isAllDay { return a.isAllDay }
        return (a.start ?? .distantFuture, a.title, a.id) < (b.start ?? .distantFuture, b.title, b.id)
    }

    /// Os primeiros dias que cabem em `lines` linhas, contando uma por cabeçalho; e quantos itens ficam de fora.
    static func fit(_ days: [Day], lines: Int) -> (days: [Day], hidden: Int) {
        var left = lines, out: [Day] = []
        for day in days where left >= 2 {
            let items = Array(day.items.prefix(left - 1))
            out.append(Day(date: day.date, items: items))
            left -= items.count + 1
        }
        return (out, days.reduce(0) { $0 + $1.items.count } - out.reduce(0) { $0 + $1.items.count })
    }

    /// Em atraso: lembrete com hora passada, ou de um dia anterior.
    static func isLate(_ item: AgendaItem, now: Date, calendar: Calendar = .current) -> Bool {
        guard item.end == nil, let due = item.start else { return false }
        return item.isAllDay ? due < calendar.startOfDay(for: now) : due < now
    }
}
