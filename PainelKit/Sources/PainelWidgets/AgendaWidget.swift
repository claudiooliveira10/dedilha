import PainelModel
import PainelThemes
import SwiftUI

/// Próximos compromissos do Calendário ou lembretes por fazer, das contas deste aparelho.
struct AgendaWidget: View {
    let tile: WidgetTile
    let isSmall: Bool
    @Environment(WidgetData.self) private var data
    @Environment(\.openURL) private var openURL

    private var isReminders: Bool { tile.kind == .reminders }

    var body: some View {
        // Um só contentor: a tarefa não recomeça quando o conteúdo muda.
        ZStack {
            switch data.agenda.access(reminders: isReminders) {
            case .unknown:
                button(isReminders ? say("Tap to show your reminders") : say("Tap to show your calendar")) { Task { await data.agenda.ask(reminders: isReminders) } }
            case .refused:
                button(isReminders ? say("Reminders access is off. Tap to open Settings") : say("Calendar access is off. Tap to open Settings"), badge: "lock.fill") { openURL(settings) }
            case .allowed:
                if let items = data.agenda.items(reminders: isReminders) {
                    TimelineView(.everyMinute) { AgendaList(tile: tile, days: Agenda.plan(items, now: $0.date), now: $0.date, isSmall: isSmall) }
                } else {
                    Notice(symbol: tile.kind.symbol, title: tile.name, message: say("Loading"))
                }
            }
        }
        .task(id: isReminders) { await data.agenda.follow(reminders: isReminders) }
        .task(id: isReminders) { await data.agenda.watch(reminders: isReminders) }
    }

    private func button(_ message: String, badge: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) { Notice(symbol: tile.kind.symbol, title: tile.name, message: message, badge: badge).contentShape(Rectangle()) }
            .buttonStyle(WidgetPress())
    }

    private var settings: URL {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(isReminders ? "Reminders" : "Calendars")")!
        #else
        URL(string: UIApplication.openSettingsURLString)!
        #endif
    }
}

struct AgendaList: View {
    let tile: WidgetTile
    let days: [Agenda.Day]
    let now: Date
    let isSmall: Bool
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if days.isEmpty {
            Notice(symbol: "checkmark.circle", title: tile.name, message: tile.kind == .reminders ? say("Nothing to do") : say("Nothing in the next 7 days"))
        } else if isSmall, let day = days.first, let item = day.items.first {
            next(item, day: day.date)
        } else {
            GeometryReader { g in
                let font = typeSize.enlarge(min(max(min(g.size.width * 0.075, g.size.height * 0.12), 12), 20), upTo: min(g.size.width * 0.1, g.size.height * 0.28))
                let line = font * 1.75
                let (shown, hidden) = Agenda.fit(days, lines: max(2, Int(g.size.height / line)))
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { day in
                        HStack {
                            Text(title(day.date)).foregroundStyle(ink.accent)
                            Spacer(minLength: 4)
                            if hidden > 0, day.id == shown.first?.id {
                                Text(verbatim: "+\(hidden)").foregroundStyle(ink.secondary).accessibilityLabel(say("\(hidden) more"))
                            }
                        }
                        .font(theme.font(size: font * 0.85)).lineLimit(1).minimumScaleFactor(0.7).frame(height: line)
                        .accessibilityAddTraits(.isHeader)
                        ForEach(day.items) { row($0, day: day.date, font: font, isNarrow: g.size.width < font * 13).frame(height: line) }
                    }
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            }
        }
    }

    /// Num só quadrado: o próximo, com o nome por inteiro.
    private func next(_ item: AgendaItem, day: Date?) -> some View {
        let isLate = Agenda.isLate(item, now: now), isNow = isNow(item), name = item.title.isEmpty ? say("Untitled") : item.title
        let when = when(item, day: day, isLate: isLate)
        return GeometryReader { g in
            let font = typeSize.enlarge(min(max(g.size.height * 0.16, 12), 26), upTo: g.size.height * 0.2)
            VStack(alignment: .leading, spacing: font * 0.2) {
                Text(title(day)).font(theme.font(size: font * 0.8)).foregroundStyle(ink.accent).lineLimit(1)
                if when != nil || isLate || isNow {
                    HStack(spacing: font * 0.25) {
                        mark(isLate: isLate, isNow: isNow)
                        if let when { Text(when).monospacedDigit() }
                    }
                    .font(theme.font(size: font * 1.3)).foregroundStyle(isLate ? ink.warning : ink.primary).lineLimit(1)
                }
                Text(name).font(theme.font(size: font * 0.9)).lineLimit(3)
            }
            .minimumScaleFactor(0.7)
            .frame(width: g.size.width, height: g.size.height, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue([isNow ? say("Now") : nil, isLate ? say("Late") : nil, title(day), when].compactMap(\.self).joined(separator: ", "))
    }

    private func row(_ item: AgendaItem, day: Date?, font: CGFloat, isNarrow: Bool) -> some View {
        let isLate = Agenda.isLate(item, now: now), isNow = isNow(item)
        let name = item.title.isEmpty ? say("Untitled") : item.title
        let when = when(item, day: day, isLate: isLate)
        return HStack(spacing: font * 0.5) {
            // Cor do calendário, com contorno para se ver em qualquer tema.
            Capsule().fill(item.tint ?? ink.accent).overlay { Capsule().strokeBorder(ink.secondary, lineWidth: 0.5) }.frame(width: 5, height: font * 1.2)
            if when != nil || isLate || isNow {
                HStack(spacing: font * 0.2) {
                    mark(isLate: isLate, isNow: isNow)
                    if let when { Text(when).monospacedDigit() }
                }
                .font(theme.font(size: font * 0.85)).foregroundStyle(isLate ? ink.warning : isNow ? ink.accent : ink.secondary).fixedSize()
            }
            // O local só aparece quando cabe por inteiro ao lado do título.
            ViewThatFits(in: .horizontal) {
                if !isNarrow, let place = item.place {
                    HStack(spacing: font * 0.5) {
                        Text(name).font(theme.font(size: font))
                        Spacer(minLength: 0)
                        Text(place).font(theme.font(size: font * 0.8)).foregroundStyle(ink.secondary)
                    }
                }
                Text(name).font(theme.font(size: font)).minimumScaleFactor(typeSize.isAccessibilitySize ? 0.65 : 0.85).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue([isNow ? say("Now") : nil, isLate ? say("Late") : nil, when, item.place].compactMap(\.self).joined(separator: ", "))
    }

    private func isNow(_ item: AgendaItem) -> Bool { item.end != nil && !item.isAllDay && (item.start ?? .distantFuture) <= now }

    /// Em atraso ou a decorrer: um símbolo, para não depender da cor.
    @ViewBuilder private func mark(isLate: Bool, isNow: Bool) -> some View {
        if isLate { Image(systemName: "exclamationmark.circle.fill") } else if isNow { Image(systemName: "play.circle.fill") }
    }

    /// Hora de início; em atraso de outro dia, a data; dia inteiro, nada.
    private func when(_ item: AgendaItem, day: Date?, isLate: Bool) -> String? {
        guard let start = item.start else { return nil }
        if isLate, let day, start < day { return start.formatted(Date.FormatStyle(locale: locale).day().month(.abbreviated)) }
        if item.isAllDay || day.map({ start < $0 }) == true { return nil }
        return start.formatted(Date.FormatStyle(locale: locale).hour().minute())
    }

    private func title(_ date: Date?) -> String {
        guard let date else { return say("No date") }
        if Calendar.current.isDate(date, inSameDayAs: now) { return say("Today") }
        if let next = Calendar.current.date(byAdding: .day, value: 1, to: now), Calendar.current.isDate(date, inSameDayAs: next) { return say("Tomorrow") }
        return date.formatted(Date.FormatStyle(locale: locale).weekday(.wide).day().month(.abbreviated))
    }
}
