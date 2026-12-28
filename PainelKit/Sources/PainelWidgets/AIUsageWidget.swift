import PainelModel
import PainelThemes
import SwiftUI

/// Limites de IA: quanto se gastou, quando se renova e, ao ritmo atual, quando se chega ao fim.
struct AIUsageWidget: View {
    let usage: [AIUsage]?
    let isSmall: Bool
    let face: WidgetFace

    var body: some View {
        if let usage, !usage.isEmpty {
            TimelineView(.everyMinute) { time in
                if isSmall { AIUsageDial(usage: usage, now: time.date, face: face) } else { AIUsageList(usage: usage, now: time.date) }
            }
        } else {
            Notice(symbol: WidgetKind.aiUsage.symbol, title: String(localized: WidgetKind.aiUsage.title),
                   message: usage == nil ? say("Turn it on in Settings, on the Mac") : say("No usage recorded yet"))
        }
    }
}

extension AIUsage.Service {
    var name: String { switch self { case .claude: "Claude"; case .codex: "Codex" } }
}

/// Num só quadrado: o limite mais gasto.
private struct AIUsageDial: View {
    let usage: [AIUsage]
    let now: Date
    let face: WidgetFace

    var body: some View {
        let all = usage.flatMap { item in item.windows.map { (item, $0) } }
        if let (item, window) = all.max(by: { $0.1.used(at: now) < $1.1.used(at: now) }) {
            let level = window.used(at: now)
            Dial(reading: Reading(value: level.formatted(.percent.precision(.fractionLength(0))), caption: item.service.name,
                                  detail: AIUsageText.window(window.minutes), words: percentInWords(level), level: level, symbol: WidgetKind.aiUsage.symbol), face: face)
        }
    }
}

private struct AIUsageList: View {
    let usage: [AIUsage]
    let now: Date
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink
    @Environment(\.locale) private var locale

    var body: some View {
        GeometryReader { g in
            let rows = CGFloat(usage.reduce(0) { $0 + $1.windows.count }), titles = CGFloat(usage.count)
            let font = min(max(min(g.size.height / (rows * 2.75 + titles * 1.5), g.size.width * 0.07), 9), 19)
            VStack(alignment: .leading, spacing: font * 0.45) {
                ForEach(usage) { item in
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: item.service.name).font(theme.font(size: font * 1.05)).foregroundStyle(ink.accent).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 4)
                        // O valor é o da última utilização do serviço: se já tem tempo, diz de quando é.
                        if now.timeIntervalSince(item.readAt) > 15 * 60 {
                            Text(say("Read \(AIUsageText.moment(item.readAt, now: now, locale: locale))")).font(theme.font(size: font * 0.75)).foregroundStyle(ink.secondary)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    ForEach(item.windows, id: \.self) { row($0, item, font) }
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }

    private func row(_ window: AIUsage.Window, _ item: AIUsage, _ font: CGFloat) -> some View {
        let level = window.used(at: now), limit = window.limitDate(readAt: item.readAt, now: now)
        let percent = level.formatted(.percent.precision(.fractionLength(0)))
        let isTight = limit != nil || level >= 0.9
        let note = if let limit { say("At this pace, full \(AIUsageText.moment(limit, now: now, locale: locale))") }
            else if now < window.resetsAt { say("Resets \(AIUsageText.moment(window.resetsAt, now: now, locale: locale))") }
            else { say("Reset since the last reading") }
        return VStack(alignment: .leading, spacing: font * 0.2) {
            HStack(spacing: font * 0.5) {
                Text(AIUsageText.window(window.minutes)).font(theme.font(size: font * 0.85)).foregroundStyle(ink.secondary).frame(width: font * 4.2, alignment: .leading)
                Capsule().fill(ink.track).overlay(alignment: .leading) {
                    GeometryReader { bar in Capsule().fill(isTight ? ink.warning : ink.accent).frame(width: max(bar.size.width * level, level > 0 ? bar.size.height : 0)) }
                }
                .frame(height: font * 0.55)
                Text(percent).font(theme.font(size: font, isValue: true)).monospacedDigit().frame(width: font * 3, alignment: .trailing)
            }
            Label { Text(note) } icon: { if isTight { Image(systemName: "exclamationmark.triangle.fill") } }
                .labelStyle(.titleAndIcon).font(theme.font(size: font * 0.75)).foregroundStyle(isTight ? ink.warning : ink.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.service.name), \(AIUsageText.window(window.minutes))")
        .accessibilityValue("\(percent), \(note)")
    }
}

enum AIUsageText {
    static func window(_ minutes: Int) -> String {
        switch minutes {
        case 10_080: say("Week")
        case 1_440: say("Day")
        default: Duration.seconds(minutes * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated).locale(spokenLocale))
        }
    }

    /// Hoje, só a hora; noutro dia, também o dia da semana, ou a data se já não for desta semana.
    static func moment(_ date: Date, now: Date, locale: Locale) -> String {
        let style = Date.FormatStyle(locale: locale)
        if Calendar.current.isDate(date, inSameDayAs: now) { return date.formatted(style.hour().minute()) }
        let isNear = abs(date.timeIntervalSince(now)) < 6 * 86_400
        return date.formatted(isNear ? style.weekday(.abbreviated).hour().minute() : style.day().month(.abbreviated))
    }
}
