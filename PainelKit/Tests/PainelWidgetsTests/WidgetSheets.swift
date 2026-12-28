#if os(macOS)
import AppKit
import PainelModel
import PainelThemes
import SwiftUI
import Testing
@testable import PainelWidgets

/// Folhas de contacto. Só correm com WIDGETS_OUT=<pasta>. Valores de exemplo, só para ver o desenho.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["WIDGETS_OUT"] != nil)) struct WidgetSheets {
    private let out = URL(filePath: ProcessInfo.processInfo.environment["WIDGETS_OUT"] ?? "/dev/null")

    private func write(_ view: some View, _ name: String) throws {
        let image = try #require(ImageRenderer(content: view).cgImage)
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try png.write(to: out.appending(path: name))
    }

    private static let themes = ["porcelana", "couro-de-sela", "latao-velho", "azulejo", "labirinto", "favo-aberto", "mare-funda", "cortina-de-veludo",
                                 "aurora", "quadro-de-giz", "continuo", "obsidiana", "escama", "raspa-de-limao", "nitido-noite"].filter { ThemeCatalog.shared.theme(id: $0) != nil }

    private func data(connected: Bool = true) async -> WidgetData {
        let defaults = freshDefaults()
        let place = WeatherPlace(Self.lisbon)!
        await WeatherStore(defaults: defaults) { _ in Self.weather }.update(place)
        let d = WidgetData(defaults: defaults)
        d.isConnected = connected
        guard connected else { return d }
        d.timers.toggle("timer", marks: [900], now: .now - 322)
        d.timers.toggle("pomodoro", marks: PomodoroPlan(focus: 1500, rest: 300).marks, now: .now - 2340)
        d.timers.toggle("stopwatch", marks: [], now: .now - 83.4); d.timers.toggle("stopwatch", marks: [])
        var mac = MacState()
        mac.volume = 0.62; mac.isMuted = false; mac.isMicMuted = true; mac.frontAppName = "Safari"; mac.frontAppBundleID = "com.apple.Safari"
        mac.nowPlaying = NowPlaying(title: "Morning Tide", artist: "The Example Band", duration: 214, position: 96, isPlaying: true, playerBundleID: "com.apple.Music")
        for i in 0..<40 {
            let x = Double(i)
            mac.stats = SystemStats(cpu: 0.35 + 0.25 * sin(x / 4), memoryUsed: 11_200_000_000, memoryTotal: 17_179_869_184,
                                    bytesInPerSecond: 2_400_000 * (1 + sin(x / 3)), bytesOutPerSecond: 310_000 * (1 + cos(x / 5)), batteryLevel: 0.81, isCharging: false)
            d.mac = mac
        }
        return d
    }

    static let lisbon = [WidgetOption.city: "Lisbon", WidgetOption.latitude: "38.7", WidgetOption.longitude: "-9.1"]
    nonisolated static let weather = Data(#"{"current":{"temperature_2m":15.2,"weather_code":61,"is_day":1},"daily":{"time":["2026-12-28","2026-12-29","2026-12-30","2026-12-31","2027-01-01","2027-01-02"],"weather_code":[2,3,45,61,0,95],"temperature_2m_max":[16.9,16.5,14.6,15,16,17],"temperature_2m_min":[9.8,9.4,7,11,10,12]}}"#.utf8)

    private func panel(_ id: String, _ data: WidgetData, cell: CGFloat = 118, items: [(Int, Int, Int, Int, WidgetTile)], columns: Int, rows: Int) -> some View {
        let theme = resolveTheme(ThemeSelection(themeID: id), custom: [], scheme: .light, increasedContrast: false)
        let gap = theme.spacing
        func length(_ n: Int) -> CGFloat { CGFloat(n) * cell + CGFloat(n - 1) * gap }
        return ZStack(alignment: .topLeading) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, i in
                WidgetView(tile: i.4, size: GridFrame(column: i.0, row: i.1, width: i.2, height: i.3))
                    .frame(width: length(i.2), height: length(i.3))
                    .offset(x: CGFloat(i.0) * (cell + gap), y: CGFloat(i.1) * (cell + gap))
            }
        }
        .frame(width: length(columns), height: length(rows), alignment: .topLeading)
        .padding(18).background { PanelBackground() }
        .environment(\.panelTheme, theme).environment(data).environment(\.locale, Locale(identifier: "en_GB"))
    }

    private func tile(_ k: WidgetKind, _ o: [String: String] = [:]) -> WidgetTile { WidgetTile(kind: k, options: o) }

    /// O id de reserva é "tipo-nome": as contagens de exemplo copiam-se para lá.
    private func alias(_ d: WidgetData) {
        for (key, kind) in [("timer", WidgetKind.timer), ("pomodoro", .pomodoro), ("stopwatch", .stopwatch)] {
            guard let run = d.timers.runs[key] else { continue }
            d.timers.toggle("\(kind.rawValue)-\(tile(kind).name)", marks: run.marks, now: .now - run.elapsed(at: .now))
        }
    }

    @Test func main() async throws {
        let d = await data()
        alias(d)
        let items: [(Int, Int, Int, Int, WidgetTile)] = [
            (0, 0, 2, 2, tile(.clock)), (2, 0, 3, 2, tile(.weather, Self.lisbon)), (5, 0, 2, 2, tile(.pomodoro)), (7, 0, 2, 2, tile(.date)),
            (0, 2, 1, 1, tile(.clock)), (1, 2, 1, 1, tile(.cpu)), (2, 2, 1, 1, tile(.memory)), (3, 2, 1, 1, tile(.battery)), (4, 2, 1, 1, tile(.micLevelMute)), (5, 2, 2, 1, tile(.stopwatch)), (7, 2, 2, 1, tile(.network)),
            (0, 3, 3, 2, tile(.nowPlaying)), (3, 3, 2, 2, tile(.volume)), (5, 3, 2, 2, tile(.timer)),
            (7, 3, 1, 1, tile(.worldClock, [WidgetOption.timeZone: "Asia/Tokyo"])), (8, 3, 1, 1, tile(.weather, Self.lisbon)),
            (7, 4, 2, 1, tile(.frontApp)),
        ]
        for id in Self.themes { try write(panel(id, d, items: items, columns: 9, rows: 5), "painel-\(id).png") }
    }

    /// Estados sem dados, células pequenas e formatos menos comuns.
    @Test func edges() async throws {
        let off = await data(connected: false), on = await data()
        alias(on)
        let empty: [(Int, Int, Int, Int, WidgetTile)] = [
            (0, 0, 2, 2, tile(.nowPlaying)), (2, 0, 1, 1, tile(.cpu)), (3, 0, 2, 1, tile(.volume)), (2, 1, 1, 1, tile(.worldClock)), (3, 1, 1, 1, tile(.weather)), (4, 1, 1, 1, tile(.photo)),
            (5, 0, 2, 2, tile(.note, [WidgetOption.title: "Today", WidgetOption.text: "Today’s three priorities\n1. Water the plants\n2. Call the workshop\n3. "])),
            (7, 0, 2, 2, tile(.timer)),
        ]
        let odd: [(Int, Int, Int, Int, WidgetTile)] = [
            (0, 0, 1, 2, tile(.volume)), (1, 0, 1, 2, tile(.cpu)), (2, 0, 3, 1, tile(.nowPlaying)), (2, 1, 3, 1, tile(.pomodoro)), (5, 0, 2, 1, tile(.clock, [WidgetOption.showsSeconds: "true"])),
            (5, 1, 2, 1, tile(.weather, Self.lisbon)), (7, 0, 2, 2, tile(.network)), (0, 2, 1, 1, tile(.volume)), (1, 2, 1, 1, tile(.timer)), (2, 2, 1, 1, tile(.nowPlaying)), (3, 2, 1, 1, tile(.network)), (4, 2, 1, 1, tile(.date)), (5, 2, 4, 1, tile(.volume)),
        ]
        for id in ["porcelana", "azulejo", "mare-funda", "quadro-de-giz"] {
            try write(panel(id, off, items: empty, columns: 9, rows: 2), "vazio-\(id).png")
            try write(panel(id, on, cell: 84, items: odd, columns: 9, rows: 3), "pequeno-\(id).png")
        }
    }

    @Test func aiUsage() async throws {
        let d = await data(), now = Date.now
        func hours(_ h: Double) -> Date { now.addingTimeInterval(h * 3600) }
        var mac = d.mac ?? MacState()
        mac.aiUsage = [
            AIUsage(service: .claude, windows: [.init(minutes: 300, used: 0.72, resetsAt: hours(2)), .init(minutes: 10_080, used: 0.38, resetsAt: hours(70))], readAt: now),
            AIUsage(service: .codex, windows: [.init(minutes: 300, used: 0.47, resetsAt: hours(-3)), .init(minutes: 10_080, used: 0.1, resetsAt: hours(120))], readAt: hours(-5)),
        ]
        d.mac = mac
        for id in ["porcelana", "azulejo", "mare-funda", "quadro-de-giz", "nitido-noite", "couro-de-sela", "favo-aberto", "nevoeiro"] {
            try write(panel(id, d, items: [(0, 0, 3, 2, tile(.aiUsage)), (3, 0, 2, 2, tile(.aiUsage)), (5, 0, 1, 1, tile(.aiUsage)), (5, 1, 1, 1, tile(.cpu))], columns: 6, rows: 2)
                .environment(\.locale, Locale(identifier: "pt_PT")), "ia-\(id).png")
        }
    }

    /// Agenda com exemplos: vários tamanhos, dia cheio e lembrete em atraso.
    @Test func agenda() throws {
        let calendar = Calendar.current, now = calendar.date(bySettingHour: 17, minute: 10, second: 0, of: .now)!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { calendar.date(byAdding: .day, value: day, to: calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)!)! }
        let events = [
            AgendaItem(id: "a", title: "Reunião com a equipa", start: at(0, 17), end: at(0, 18), place: "Sala 2", tint: .blue),
            AgendaItem(id: "b", title: "Dentista", start: at(0, 18, 30), end: at(0, 19), place: "Rua do Comércio, 12", tint: .red),
            AgendaItem(id: "c", title: "Aniversário da Rita", start: at(1, 0), end: at(2, 0), isAllDay: true, tint: .yellow),
            AgendaItem(id: "d", title: "Entregar a proposta ao cliente antes do almoço", start: at(1, 11), end: at(1, 12), tint: .green),
            AgendaItem(id: "e", title: "Jantar", start: at(3, 20), end: at(3, 22), tint: .purple),
        ]
        let reminders = [
            AgendaItem(id: "1", title: "Pagar a luz", start: at(-2, 0), isAllDay: true, tint: .orange),
            AgendaItem(id: "2", title: "Ligar à oficina", start: at(0, 18), tint: .blue),
            AgendaItem(id: "3", title: "Comprar pilhas", tint: .gray),
        ]
        for id in ["porcelana", "azulejo", "mare-funda", "quadro-de-giz", "nitido-noite", "couro-de-sela"] {
            let theme = resolveTheme(ThemeSelection(themeID: id), custom: [], scheme: .light, increasedContrast: false)
            func list(_ kind: WidgetKind, _ items: [AgendaItem], _ w: CGFloat, _ h: CGFloat) -> some View {
                AgendaList(tile: tile(kind), days: Agenda.plan(items, now: now), now: now, isSmall: w < 150).modifier(TileSurface(tint: nil)).frame(width: w, height: h)
            }
            let view = HStack(alignment: .top, spacing: 14) {
                list(.agenda, events, 380, 250)
                VStack(spacing: 14) { list(.agenda, events, 250, 118); list(.agenda, events, 118, 118) }
                list(.reminders, reminders, 250, 250)
            }
            .padding(18).background { PanelBackground() }.environment(\.panelTheme, theme).environment(\.locale, Locale(identifier: "pt_PT"))
            try write(view, "agenda-\(id).png")
        }
    }
}
#endif
