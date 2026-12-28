import PainelModel
import PainelThemes
import SwiftUI

struct WeatherWidget: View {
    let tile: WidgetTile
    let size: GridFrame
    @Environment(WidgetData.self) private var data
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let place = WeatherPlace(tile.options) {
            // Um só contentor: a tarefa não recomeça quando o conteúdo muda.
            ZStack {
                if let report = data.weather.report(place) {
                    loaded(report, problem: data.weather.problems[place.key])
                } else if let problem = data.weather.problems[place.key] {
                    Button { Task { await data.weather.update(place, force: true) } } label: {
                        Notice(symbol: problem == .offline ? "wifi.slash" : "exclamationmark.icloud", title: city,
                               message: problem == .offline ? say("No internet. Tap to try again") : say("Weather unavailable. Tap to try again"))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(WidgetPress())
                } else {
                    Notice(symbol: tile.kind.symbol, title: city, message: say("Loading"))
                }
            }
            .task(id: place) { await data.weather.follow(place) }
        } else {
            Notice(symbol: tile.kind.symbol, title: String(localized: tile.kind.title), message: say("Edit to choose a city"))
        }
    }

    private var city: String { tile.option(WidgetOption.city) ?? String(localized: tile.kind.title) }

    private func loaded(_ r: WeatherReport, problem: WeatherProblem?) -> some View {
        VStack(spacing: 4) {
            Dial(reading: reading(r), face: tile.face(theme: theme.theme))
                .accessibilityHint(Sky(code: r.code, isDay: r.isDay).name)
            if size.width >= 3, size.height >= 2, r.days.count > 1 { forecast(Array(r.days.dropFirst().prefix((size.width >= 4 ? 5 : 4) - (typeSize.isAccessibilitySize ? 1 : 0)))) }
            footer(r, problem)
        }
    }

    private func reading(_ r: WeatherReport) -> Reading {
        let sky = Sky(code: r.code, isDay: r.isDay), today = r.days.first
        let isLarge = size.width * size.height > 1
        // A escala vai da mínima à máxima de hoje.
        let level = today.map { $0.high > $0.low ? min(max((r.temperature - $0.low) / ($0.high - $0.low), 0), 1) : 0.5 }
        let range = today.map { "↑\(degrees($0.high)) ↓\(degrees($0.low))" }
        return Reading(value: degrees(r.temperature), caption: city, detail: (isLarge && size.width > 1 ? [tile.face(theme: theme.theme) == .palavras ? nil : sky.name, range] : [range]).compactMap(\.self).joined(separator: " · "),
                       words: sky.name, level: level, symbol: sky.symbol)
    }

    private func degrees(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, usage: .weather, hidesScaleName: true, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
    }

    private func forecast(_ days: [WeatherReport.Day]) -> some View {
        var style = Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.abbreviated)
        style.calendar = Calendar(identifier: .gregorian)
        return HStack(spacing: 0) {
            ForEach(days, id: \.date) { day in
                let sky = Sky(code: day.code, isDay: true)
                VStack(spacing: 2) {
                    Text(day.date.formatted(style)).foregroundStyle(ink.secondary)
                    Image(systemName: sky.symbol).foregroundStyle(ink.accent).frame(height: 18 * typeSize.widgetScale)
                    Text(degrees(day.high))
                    Text(degrees(day.low)).foregroundStyle(ink.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(day.date.formatted(style.weekday(.wide)))
                .accessibilityValue("\(sky.name), \(degrees(day.high)), \(degrees(day.low))")
            }
        }
        .font(theme.font(size: 13 * typeSize.widgetScale)).lineLimit(1).minimumScaleFactor(0.7)
        .padding(.top, 4)
        .overlay(alignment: .top) { Rectangle().fill(ink.track).frame(height: 1) }
    }

    /// A licença da Open-Meteo pede a ligação junto dos dados.
    private func footer(_ r: WeatherReport, _ problem: WeatherProblem?) -> some View {
        HStack(spacing: 6) {
            if problem != nil {
                Label(r.fetchedAt.formatted(Date.FormatStyle(locale: locale).hour().minute()), systemImage: "wifi.slash")
                    .foregroundStyle(ink.warning)
                    .accessibilityLabel(say("Not updated since \(r.fetchedAt.formatted(Date.FormatStyle(locale: locale).hour().minute()))"))
            }
            Button { openURL(URL(string: "https://open-meteo.com/")!) } label: {
                Text(verbatim: size.width > 1 ? say("Weather data by Open-Meteo.com") : "Open-Meteo.com").underline()
                    .padding(.vertical, 16).contentShape(Rectangle())
            }
            .buttonStyle(WidgetPress())
            // O alvo é mais alto do que o texto, sem ocupar mais espaço.
            .padding(.vertical, -16)
            .foregroundStyle(ink.secondary)
            .accessibilityRemoveTraits(.isButton).accessibilityAddTraits(.isLink)
        }
        .font(theme.font(size: typeSize.enlarge(10, upTo: size.height > 1 ? 16 : 12))).lineLimit(1).minimumScaleFactor(0.7)
    }
}
