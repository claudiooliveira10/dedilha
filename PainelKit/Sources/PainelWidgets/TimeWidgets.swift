import PainelModel
import PainelThemes
import SwiftUI

extension Date {
    /// Horas e minutos para mostrar; em 12 horas, AM/PM vem à parte.
    func clockParts(zone: TimeZone, uses24h: Bool?, seconds: Bool, locale: Locale) -> (time: String, period: String?) {
        var parts = Locale.Components(locale: locale)
        if let uses24h { parts.hourCycle = uses24h ? .zeroToTwentyThree : .oneToTwelve }
        let locale = Locale(components: parts)
        let is24 = [.zeroToTwentyThree, .oneToTwentyFour].contains(locale.hourCycle)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.hour, .minute, .second], from: self)
        let h = c.hour!, shown = is24 ? h : (h + 11) % 12 + 1
        var time = String(format: is24 ? "%02d:%02d" : "%d:%02d", shown, c.minute!)
        if seconds { time += String(format: ":%02d", c.second!) }
        guard !is24 else { return (time, nil) }
        calendar.locale = locale
        return (time, h < 12 ? calendar.amSymbol : calendar.pmSymbol)
    }

    func hands(zone: TimeZone, seconds: Bool) -> ClockHands {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.hour, .minute, .second], from: self)
        return ClockHands(hour: c.hour!, minute: c.minute!, second: seconds ? c.second : nil)
    }
}

/// Atualiza ao segundo só se os mostrar; caso contrário, na mudança de minuto.
struct ClockTimeline<Content: View>: View {
    let seconds: Bool
    @ViewBuilder let content: (Date) -> Content
    var body: some View {
        if seconds {
            TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { content($0.date) }
        } else {
            TimelineView(.everyMinute) { content($0.date) }
        }
    }
}

struct ClockWidget: View {
    let tile: WidgetTile
    let zone: TimeZone?
    let caption: String?
    @Environment(\.panelTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        let seconds = tile.flag(WidgetOption.showsSeconds) ?? false
        ClockTimeline(seconds: seconds) { Dial(reading: reading($0, seconds), face: tile.face(theme: theme.theme)) }
    }

    private func reading(_ now: Date, _ seconds: Bool) -> Reading {
        let here = TimeZone.autoupdatingCurrent, zone = zone ?? here
        let parts = now.clockParts(zone: zone, uses24h: tile.flag(WidgetOption.uses24h), seconds: seconds, locale: locale)
        let hands = now.hands(zone: zone, seconds: seconds)
        let isPortuguese = spokenLocale.language.languageCode == .portuguese
        // Os ponteiros têm escala própria; os outros mostradores enchem ao longo da hora.
        return Reading(value: parts.time, caption: caption,
                       detail: [parts.period, caption == nil ? nil : offset(zone, from: here, now)].compactMap(\.self).joined(separator: " · ").nonEmpty,
                       words: timeInWords(hour: hands.hour, minute: hands.minute, portuguese: isPortuguese),
                       level: Double(hands.minute) / 60 + Double(hands.second ?? 0) / 3600, hands: hands)
    }

    /// "Amanhã, +9 h": dia e diferença em relação ao fuso deste aparelho.
    private func offset(_ zone: TimeZone, from here: TimeZone, _ now: Date) -> String {
        dayAndOffset(zone, from: here, now)
    }
}

func dayAndOffset(_ zone: TimeZone, from here: TimeZone, _ now: Date) -> String {
    let there = zone.secondsFromGMT(for: now), ours = here.secondsFromGMT(for: now)
    func day(_ offset: Int) -> Int { Int(((now.timeIntervalSince1970 + Double(offset)) / 86400).rounded(.down)) }
    let shift = day(there) - day(ours)
    let name = shift > 0 ? say("Tomorrow") : shift < 0 ? say("Yesterday") : say("Today")
    let hours = Double(there - ours) / 3600
    if hours == 0 { return "\(name), \(say("same time"))" }
    return "\(name), \(hours.formatted(.number.precision(.fractionLength(0...2)).sign(strategy: .always()))) h"
}

extension String { var nonEmpty: String? { isEmpty ? nil : self } }

struct WorldClockWidget: View {
    let tile: WidgetTile
    @Environment(\.locale) private var locale

    var body: some View {
        if let zone = tile.option(WidgetOption.timeZone).flatMap(TimeZone.init(identifier:)) {
            ClockWidget(tile: tile, zone: zone, caption: tile.option(WidgetOption.title) ?? tile.option(WidgetOption.city) ?? city(zone))
        } else {
            Notice(symbol: tile.kind.symbol, title: String(localized: tile.kind.title), message: say("Edit to choose a city"))
        }
    }

    private func city(_ zone: TimeZone) -> String {
        Date.now.formatted(Date.FormatStyle(locale: locale, timeZone: zone).timeZone(.exemplarLocation))
    }
}

struct DateWidget: View {
    let tile: WidgetTile
    let size: GridFrame
    @Environment(\.panelTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        ClockTimeline(seconds: false) { now in
            if size.width > 1, size.height > 1 { MonthGrid(now: now, showsHeadline: size.height > 2) } else { Dial(reading: reading(now), face: tile.face(theme: theme.theme)) }
        }
    }

    private func reading(_ now: Date) -> Reading {
        let calendar = Calendar.autoupdatingCurrent, day = calendar.component(.day, from: now)
        let days = calendar.range(of: .day, in: .month, for: now)!.count
        let style = Date.FormatStyle(locale: locale, calendar: calendar)
        let weekday = now.formatted(style.weekday(size.width > 1 ? .wide : .abbreviated))
        // Num só quadrado, os mostradores redondos não têm lugar para o mês: vai junto do dia da semana.
        let isRound = size.width * size.height == 1 && tile.face(theme: theme.theme).isDial
        return Reading(value: now.formatted(style.day()), caption: isRound ? "\(weekday) · \(now.formatted(style.month(.abbreviated)))" : weekday,
                       detail: now.formatted(style.month(.wide).year()), words: inWords(day), level: Double(day) / Double(days))
    }
}

/// Mês completo no calendário do aparelho, com o dia de hoje na forma das teclas do tema.
private struct MonthGrid: View {
    let now: Date
    let showsHeadline: Bool
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink
    @Environment(\.locale) private var locale

    var body: some View {
        let calendar = calendar
        let month = MonthDays(now, calendar: calendar)
        let style = Date.FormatStyle(locale: locale, calendar: calendar)
        GeometryReader { g in
            let rows = CGFloat(month.weeks + 1), header = g.size.height * (showsHeadline ? 0.2 : 0.17)
            let cell = CGSize(width: g.size.width / 7, height: (g.size.height - header) / rows)
            let font = min(cell.height * 0.62, cell.width * 0.5, 24)
            VStack(spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    headline(now.formatted(style.weekday(.wide)), now.formatted(style.month(.wide)))
                    headline(now.formatted(style.weekday(.abbreviated)), now.formatted(style.month(.wide)))
                    headline(now.formatted(style.weekday(.abbreviated)), now.formatted(style.month(.abbreviated)))
                }
                .font(theme.font(size: min(header * 0.62, g.size.width * 0.1))).lineLimit(1)
                .frame(height: header)
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Array(month.symbols.enumerated()), id: \.offset) { Text($1).foregroundStyle(ink.secondary).frame(width: cell.width, height: cell.height) }
                    }
                    ForEach(0..<month.weeks, id: \.self) { week in
                        GridRow {
                            ForEach(0..<7, id: \.self) { column in
                                let day = week * 7 + column - month.leading + 1, isToday = day == month.today
                                Text(day >= 1 && day <= month.count ? day.formatted(.number.locale(locale)) : "")
                                    .foregroundStyle(isToday ? ink.onAccent : ink.primary)
                                    .frame(width: cell.width, height: cell.height)
                                    .background { if isToday { TileShape(theme.theme.shape).fill(ink.accent).frame(width: min(cell.width, font * 2.3), height: min(cell.height, font * 1.75)) } }
                            }
                        }
                    }
                }
                .font(theme.font(size: font, isValue: true)).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(say("Date"))
        .accessibilityValue(now.formatted(style.weekday(.wide).day().month(.wide).year()))
    }

    /// Calendário e primeiro dia da semana do aparelho, com os nomes na língua da app.
    private var calendar: Calendar {
        var c = Calendar.current
        let first = c.firstWeekday
        c.locale = locale
        c.firstWeekday = first
        return c
    }

    private func headline(_ weekday: String, _ month: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(weekday).foregroundStyle(ink.primary)
            Spacer(minLength: 6)
            Text(month).foregroundStyle(ink.accent)
        }
    }
}

struct MonthDays {
    let count: Int, today: Int, leading: Int, weeks: Int
    let symbols: [String]

    init(_ now: Date, calendar: Calendar) {
        let start = calendar.dateInterval(of: .month, for: now)!.start
        count = calendar.range(of: .day, in: .month, for: now)!.count
        today = calendar.component(.day, from: now)
        leading = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        weeks = (leading + count + 6) / 7
        let names = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        symbols = Array(names[first...] + names[..<first])
    }
}

// MARK: Contagens

/// Redesenha ao segundo enquanto conta, alinhado com o início da contagem; parado, não gasta nada.
private struct RunTimeline<Content: View>: View {
    let run: TimerRun?
    @ViewBuilder let content: (Date) -> Content
    var body: some View {
        if let run, let start = run.startedAt {
            TimelineView(.periodic(from: start.addingTimeInterval(-run.banked), by: 1)) { content($0.date) }
        } else {
            content(.now)
        }
    }
}

/// Num widget de uma célula, a própria tecla começa e pausa; nos maiores há botões.
private struct Countable<Controls: View>: View {
    let reading: Reading
    let face: WidgetFace
    let isSmall: Bool
    let isRunning: Bool
    var buttons = 2
    let toggle: () -> Void
    @ViewBuilder let controls: (CGFloat) -> Controls

    var body: some View {
        if isSmall {
            Button(action: toggle) { Dial(reading: reading, face: face).contentShape(Rectangle()) }
                .buttonStyle(WidgetPress())
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(reading.caption ?? "")
                .accessibilityValue(reading.spoken)
                .accessibilityHint(isRunning ? say("Pause") : say("Start"))
                .accessibilityAction { toggle() }
        } else {
            WithControls(count: buttons) {
                Dial(reading: reading, face: face)
            } controls: { side in
                controls(side)
                WidgetButton(symbol: isRunning ? "pause.fill" : "play.fill", label: isRunning ? say("Pause") : say("Start"), isMain: true, side: side, action: toggle)
            }
        }
    }
}

private struct ResetButton: View {
    let store: TimerStore, id: String, side: CGFloat
    var body: some View {
        WidgetButton(symbol: "arrow.counterclockwise", label: say("Reset"), side: side) { store.reset(id) }
            .disabled(store.runs[id] == nil).opacity(store.runs[id] == nil ? 0.45 : 1)
    }
}

struct TimerWidget: View {
    let tile: WidgetTile
    let id: String
    let isSmall: Bool
    @Environment(WidgetData.self) private var data
    @Environment(\.panelTheme) private var theme

    var body: some View {
        let run = data.timers.runs[id], marks = [tile.minutes(WidgetOption.minutes, default: 5)]
        RunTimeline(run: run) { now in
            Countable(reading: reading(run, total: run?.marks.last ?? marks[0], now), face: tile.face(theme: theme.theme), isSmall: isSmall,
                      isRunning: run?.startedAt != nil && run?.isFinished(at: now) != true, toggle: { data.timers.toggle(id, marks: marks) }) { side in
                ResetButton(store: data.timers, id: id, side: side)
            }
        }
        .contextMenu { if isSmall, run != nil { Button(say("Reset")) { data.timers.reset(id) } } }
    }

    private func reading(_ run: TimerRun?, total: TimeInterval, _ now: Date) -> Reading {
        let left = remaining(total, run?.elapsed(at: now) ?? 0), isDone = run?.isFinished(at: now) == true
        return Reading(value: clockText(left), caption: tile.name, detail: isDone ? say("Time’s up") : run?.startedAt == nil && run != nil ? say("Paused") : nil,
                       words: isDone ? say("Time’s up") : durationInWords(left), level: total > 0 ? left / total : 0, countsDown: true, symbol: isDone ? "bell.fill" : nil)
    }
}

/// Segundos inteiros que faltam, arredondados para cima: só mostra 0:00 quando acabou.
func remaining(_ total: TimeInterval, _ elapsed: TimeInterval) -> TimeInterval { max(0, (total - elapsed - 0.01).rounded(.up)) }

struct StopwatchWidget: View {
    let tile: WidgetTile
    let id: String
    let isSmall: Bool
    @Environment(WidgetData.self) private var data
    @Environment(\.panelTheme) private var theme

    var body: some View {
        let run = data.timers.runs[id]
        RunTimeline(run: run) { now in
            let t = run?.elapsed(at: now) ?? 0, isPaused = run != nil && run?.startedAt == nil
            Countable(reading: Reading(value: clockText(t, tenths: isPaused), caption: tile.name, detail: isPaused ? say("Paused") : nil,
                                       words: durationInWords(t), level: t.truncatingRemainder(dividingBy: 60) / 60),
                      face: tile.face(theme: theme.theme), isSmall: isSmall, isRunning: run?.startedAt != nil,
                      toggle: { data.timers.toggle(id, marks: []) }) { side in
                ResetButton(store: data.timers, id: id, side: side)
            }
        }
        .contextMenu { if isSmall, run != nil { Button(say("Reset")) { data.timers.reset(id) } } }
    }
}

struct PomodoroWidget: View {
    let tile: WidgetTile
    let id: String
    let isSmall: Bool
    @Environment(WidgetData.self) private var data
    @Environment(\.panelTheme) private var theme

    var body: some View {
        let run = data.timers.runs[id]
        let plan = PomodoroPlan(focus: tile.minutes(WidgetOption.minutes, default: 25), rest: tile.minutes(WidgetOption.breakMinutes, default: 5))
        RunTimeline(run: run) { now in
            Countable(reading: reading(run ?? TimerRun(marks: plan.marks), now), face: tile.face(theme: theme.theme), isSmall: isSmall,
                      isRunning: run?.startedAt != nil && run?.isFinished(at: now) != true, buttons: 3, toggle: { data.timers.toggle(id, marks: plan.marks) }) { side in
                ResetButton(store: data.timers, id: id, side: side)
                WidgetButton(symbol: "forward.end.fill", label: say("Skip to next period"), side: side) { data.timers.skip(id) }
                    .disabled(run == nil).opacity(run == nil ? 0.45 : 1)
            }
        }
        .contextMenu {
            if isSmall, run != nil {
                Button(say("Skip to next period")) { data.timers.skip(id) }
                Button(say("Reset")) { data.timers.reset(id) }
            }
        }
    }

    private func reading(_ run: TimerRun, _ now: Date) -> Reading {
        let phase = run.phase(at: now)
        guard phase < run.marks.count else {
            return Reading(value: clockText(0), caption: tile.name, detail: say("Session complete"), words: say("Session complete"), level: 0, countsDown: true, symbol: "checkmark")
        }
        let start = phase == 0 ? 0 : run.marks[phase - 1], length = run.marks[phase] - start
        let left = remaining(length, run.elapsed(at: now) - start), isFocus = PomodoroPlan.isFocus(phase)
        let name = isFocus ? say("Focus") : PomodoroPlan.isLongBreak(phase) ? say("Long break") : say("Break")
        return Reading(value: clockText(left), caption: name, detail: say("\(PomodoroPlan.round(phase)) of \(PomodoroPlan.rounds)"),
                       words: durationInWords(left), level: left / length, countsDown: true, symbol: isFocus ? "brain.head.profile" : "cup.and.saucer.fill")
    }
}
