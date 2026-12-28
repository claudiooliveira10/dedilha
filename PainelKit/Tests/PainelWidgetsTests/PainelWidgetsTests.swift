import Foundation
import ImageIO
import PainelModel
import SwiftUI
import Testing
@testable import PainelWidgets

/// Preferências só em memória: os testes não deixam ficheiros no Mac.
final class MemoryDefaults: UserDefaults {
    nonisolated(unsafe) private var values: [String: Data] = [:]
    override func data(forKey key: String) -> Data? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value as? Data }
}
func freshDefaults() -> UserDefaults { MemoryDefaults() }
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

@MainActor struct TimerTests {
    @Test func survivesRelaunchAndSleep() {
        let defaults = freshDefaults(), start = Date.now.addingTimeInterval(-100)
        let first = TimerStore(defaults: defaults)
        first.toggle("a", marks: [300], now: start)
        // Outra instância, 100 s depois, sem ninguém a contar pelo meio.
        let again = TimerStore(defaults: defaults)
        #expect(abs(again.runs["a"]!.elapsed(at: start.addingTimeInterval(100)) - 100) < 0.001)
        #expect(again.runs["a"]!.isFinished(at: start.addingTimeInterval(10_000)))
        #expect(again.runs["a"]!.elapsed(at: start.addingTimeInterval(10_000)) == 300)
    }

    @Test func pauseKeepsTimeAndFinishedRestarts() {
        let store = TimerStore(defaults: freshDefaults())
        store.toggle("a", marks: [60], now: t0)
        store.toggle("a", marks: [60], now: t0 + 20)
        #expect(store.runs["a"]?.startedAt == nil)
        #expect(store.runs["a"]!.elapsed(at: t0 + 500) == 20)
        store.toggle("a", marks: [60], now: t0 + 500)
        #expect(store.runs["a"]!.elapsed(at: t0 + 510) == 30)
        store.toggle("a", marks: [90], now: t0 + 600)
        #expect(store.runs["a"] == TimerRun(startedAt: t0 + 600, banked: 0, marks: [90]))
        store.reset("a")
        #expect(store.runs.isEmpty)
    }

    @Test func clockMovedBackDoesNotGoNegative() {
        #expect(TimerRun(startedAt: t0, marks: [60]).elapsed(at: t0 - 3600) == 0)
    }

    @Test func ringsOncePerPhaseAndStops() async throws {
        let store = TimerStore(defaults: freshDefaults())
        var rings = 0
        store.onMark = { rings += 1 }
        store.toggle("a", marks: [0.5, 4])
        for _ in 0..<1000 where store.runs["a"]?.startedAt != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(rings == 2)
        #expect(store.runs["a"] == TimerRun(startedAt: nil, banked: 4, marks: [0.5, 4]))
    }

    @Test func staysSilentWhenItEndedLongAgo() async throws {
        let defaults = freshDefaults()
        let saved = ["a": TimerRun(startedAt: .now - 4000, marks: [60])]
        defaults.set(try JSONEncoder().encode(saved), forKey: "widgets.timers")
        let store = TimerStore(defaults: defaults)
        var rings = 0
        store.onMark = { rings += 1 }
        for _ in 0..<200 where store.runs["a"]?.startedAt != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(store.runs["a"]?.startedAt == nil)
        #expect(rings == 0)
    }

    @Test func pomodoroCycle() {
        let plan = PomodoroPlan(focus: 1500, rest: 300)
        #expect(plan.marks.last == 7800)
        let run = TimerRun(startedAt: t0, marks: plan.marks)
        #expect(run.phase(at: t0) == 0 && PomodoroPlan.isFocus(0))
        #expect(run.phase(at: t0 + 1500) == 1 && !PomodoroPlan.isFocus(1))
        #expect(run.phase(at: t0 + 1800) == 2 && PomodoroPlan.round(2) == 2)
        #expect(PomodoroPlan.isLongBreak(run.phase(at: t0 + 7000)))
        #expect(run.phase(at: t0 + 90_000) == 8)
    }

    @Test func skipping() {
        let store = TimerStore(defaults: freshDefaults())
        store.toggle("p", marks: [10, 20], now: t0)
        store.skip("p", now: t0 + 3)
        #expect(store.runs["p"]!.elapsed(at: t0 + 4) == 11)
        store.skip("p", now: t0 + 4)
        #expect(store.runs["p"]!.isFinished(at: t0 + 4) && store.runs["p"]!.startedAt == nil)
    }

    @Test func removedTilesStop() {
        let store = TimerStore(defaults: freshDefaults()), kept = UUID(), gone = UUID()
        for id in [kept, gone] { store.toggle(id.uuidString, marks: [60], now: t0) }
        store.keep([kept])
        #expect(Set(store.runs.keys) == [kept.uuidString])
    }

    @Test func remainingRoundsUp() {
        #expect(remaining(60, 0) == 60)
        #expect(remaining(60, 0.5) == 60)
        #expect(remaining(60, 1.001) == 59)
        #expect(remaining(60, 59.5) == 1)
        #expect(remaining(60, 60) == 0)
        #expect(clockText(3845) == "1:04:05")
    }
}

struct TimeTests {
    private func instant(_ s: String) -> Date { try! Date(s, strategy: .iso8601) }

    @Test func zonesAcrossTheDateLineAndSummerTime() {
        let now = instant("2026-07-01T23:30:00Z")
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!, lisbon = TimeZone(identifier: "Europe/Lisbon")!, delhi = TimeZone(identifier: "Asia/Kolkata")!
        #expect(now.hands(zone: tokyo, seconds: false) == ClockHands(hour: 8, minute: 30))
        #expect(now.hands(zone: lisbon, seconds: false).hour == 0)
        #expect(dayAndOffset(tokyo, from: .gmt, now).contains("9"))
        #expect(dayAndOffset(tokyo, from: lisbon, now).hasPrefix(say("Today")))
        #expect(dayAndOffset(tokyo, from: .gmt, now).hasPrefix(say("Tomorrow")))
        #expect(dayAndOffset(.gmt, from: tokyo, now).hasPrefix(say("Yesterday")))
        #expect(now.hands(zone: delhi, seconds: false) == ClockHands(hour: 5, minute: 0))
    }

    @Test func twelveAndTwentyFourHours() {
        let midnight = instant("2026-01-01T00:05:09Z"), us = Locale(identifier: "en_US"), pt = Locale(identifier: "pt_PT")
        #expect(midnight.clockParts(zone: .gmt, uses24h: nil, seconds: false, locale: us) == ("12:05", "AM"))
        #expect(midnight.clockParts(zone: .gmt, uses24h: true, seconds: true, locale: us) == ("00:05:09", nil))
        #expect(midnight.clockParts(zone: .gmt, uses24h: nil, seconds: false, locale: pt).time == "00:05")
        #expect((midnight + 12 * 3600).clockParts(zone: .gmt, uses24h: false, seconds: false, locale: us) == ("12:05", "PM"))
    }

    @Test(arguments: [(2, 40, "vinte para as três", "twenty to three"), (12, 45, "um quarto para a uma", "quarter to one"),
                      (0, 0, "meia-noite", "midnight"), (15, 0, "três em ponto", "three o’clock"), (13, 30, "uma e meia", "half past one"),
                      (23, 59, "um para a meia-noite", "one minute to midnight"), (8, 22, "oito e vinte e dois", "twenty-two minutes past eight"),
                      (11, 50, "dez para o meio-dia", "ten to noon")])
    func words(_ h: Int, _ m: Int, _ pt: String, _ en: String) {
        #expect(timeInWords(hour: h, minute: m, portuguese: true) == pt)
        #expect(timeInWords(hour: h, minute: m, portuguese: false) == en)
    }

    @Test func monthGridFollowsTheCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        let monday = MonthDays(instant("2026-02-28T12:00:00Z"), calendar: calendar)
        #expect((monday.count, monday.today, monday.leading, monday.weeks) == (28, 28, 6, 5))
        calendar.firstWeekday = 1
        #expect(MonthDays(instant("2026-02-28T12:00:00Z"), calendar: calendar).weeks == 4)
    }
}

@MainActor struct WeatherTests {
    nonisolated static let sample = Data(#"{"current":{"temperature_2m":15.2,"weather_code":2,"is_day":1},"daily":{"time":["2026-12-28","2026-12-29","2026-12-30"],"weather_code":[2,null,45],"temperature_2m_max":[16.9,16.5,14.6],"temperature_2m_min":[9.8,9.4,7.0]}}"#.utf8)
    private let place = WeatherPlace([WidgetOption.latitude: "38.7223", WidgetOption.longitude: "-9.1393"])!

    @Test func onlyACoarsePlaceLeavesTheDevice() {
        #expect(place.url.absoluteString.contains("latitude=38.7&longitude=-9.1&"))
        #expect(WeatherPlace([WidgetOption.latitude: "nan", WidgetOption.longitude: "0"]) == nil)
        #expect(WeatherPlace([WidgetOption.latitude: "91", WidgetOption.longitude: "0"]) == nil)
        #expect(WeatherPlace([:]) == nil)
    }

    @Test func cachesAndSurvivesFailure() async {
        let defaults = freshDefaults(), calls = Counter(), now = Date.now
        let store = WeatherStore(defaults: defaults) { _ in await calls.add(); return Self.sample }
        await store.update(place, now: now)
        await store.update(place, now: now + 60)
        #expect(await calls.count == 1)
        #expect(store.report(place)?.days.map(\.code) == [2, 45])

        let offline = WeatherStore(defaults: defaults) { _ in throw URLError(.notConnectedToInternet) }
        await offline.update(place, now: now + 3600)
        #expect(offline.problems[place.key] == .offline)
        #expect(offline.report(place, now: now + 3600)?.temperature == 15.2)
        #expect(offline.report(place, now: now + 7 * 3600) == nil)
    }

    @Test func badReplyIsUnavailableAndCancellationIsNot() async {
        let bad = WeatherStore(defaults: freshDefaults()) { _ in Data("{}".utf8) }
        await bad.update(place)
        #expect(bad.problems[place.key] == .unavailable && bad.report(place) == nil)
        let cancelled = WeatherStore(defaults: freshDefaults()) { _ in throw URLError(.cancelled) }
        await cancelled.update(place)
        #expect(cancelled.problems.isEmpty)
    }

    @Test func citySearch() throws {
        let cities = try City.decode(Data(#"{"results":[{"id":1,"name":"Porto","latitude":41.1485,"longitude":-8.61097,"timezone":"Europe/Lisbon","country":"Portugal"}]}"#.utf8))
        #expect(cities.first?.options == ["city": "Porto", "latitude": "41.1", "longitude": "-8.6", "timeZone": "Europe/Lisbon"])
        #expect(try City.decode(Data("{}".utf8)).isEmpty)
    }

    /// Só com REDE=1: confirma que o serviço real responde no formato esperado.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["REDE"] != nil)) func realService() async throws {
        let city = try #require(try await City.find("Porto").first)
        let store = WeatherStore(defaults: freshDefaults()), place = try #require(WeatherPlace(city.options))
        await store.update(place)
        #expect(store.problems.isEmpty)
        #expect(store.report(place)?.days.count == 6)
    }
}

private actor Counter { var count = 0; func add() { count += 1 } }

@MainActor struct WidgetDataTests {
    @Test func staleMacStateIsNeverLive() {
        let data = WidgetData(defaults: freshDefaults())
        var mac = MacState()
        mac.stats = SystemStats(cpu: 0.4, memoryUsed: 1, memoryTotal: 2, bytesInPerSecond: 0, bytesOutPerSecond: 0)
        data.isConnected = true; data.mac = mac
        #expect(data.liveMac == mac && data.history.count == 1)
        mac.volume = 0.3; data.mac = mac
        #expect(data.history.count == 1)
        data.isConnected = false
        #expect(data.liveMac == nil && data.history.isEmpty)
    }

    @Test func optionsAndVariants() {
        let tile = WidgetTile(kind: .timer, variant: 99, options: [WidgetOption.minutes: "-3", WidgetOption.showsSeconds: "true"])
        #expect(tile.minutes(WidgetOption.minutes, default: 5) == 300)
        #expect(tile.flag(WidgetOption.showsSeconds) == true && tile.flag(WidgetOption.uses24h) == nil)
    }

    @Test func sliding() {
        let wide = CGSize(width: 200, height: 100), square = CGSize(width: 100, height: 100)
        #expect(SliderMath.level(start: .zero, now: CGPoint(x: 50, y: 0), from: 0.5, size: wide, face: .barra) == 0.75)
        #expect(SliderMath.level(start: .zero, now: CGPoint(x: 500, y: 0), from: 0.5, size: wide, face: .barra) == 1)
        #expect(SliderMath.level(start: CGPoint(x: 0, y: 80), now: CGPoint(x: 0, y: 30), from: 0.2, size: square, face: .nivel) == 0.7)
        let quarter = SliderMath.level(start: CGPoint(x: 50, y: 0), now: CGPoint(x: 100, y: 50), from: 0.2, size: square, face: .anel)
        #expect(abs(quarter - 0.53333) < 0.0001)
        // Passar de um lado ao outro da junção não dá um salto.
        let across = SliderMath.level(start: CGPoint(x: 0, y: 49), now: CGPoint(x: 0, y: 51), from: 0.5, size: square, face: .anel)
        #expect(abs(across - 0.5) < 0.02)
    }

    @Test func smallTextGrowsWithTheSystemSizeUpToTheRoomAvailable() {
        #expect(DynamicTypeSize.large.enlarge(12, upTo: 100) == 12)
        #expect(DynamicTypeSize.accessibility3.enlarge(12, upTo: 100) > 18)
        #expect(DynamicTypeSize.accessibility3.enlarge(12, upTo: 15) == 15)
        #expect(DynamicTypeSize.accessibility3.enlarge(12, upTo: 8) == 12)
        let sizes = DynamicTypeSize.allCases.map(\.widgetScale)
        #expect(sizes == sizes.sorted())
    }

    @Test func aChangedAppIconIsDrawnAgain() throws {
        func png(_ side: Int) throws -> Data {
            let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            let data = NSMutableData(), target = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
            #expect(CGImageDestinationFinalize(target))
            return data as Data
        }
        let data = WidgetData(defaults: freshDefaults())
        var offered = try png(8)
        data.assets = { _ in offered }
        #expect(FrontAppWidget.picture("app.x", data)?.width == 8)
        offered = try png(16)
        #expect(FrontAppWidget.picture("app.x", data)?.width == 16)
    }

    #if os(macOS)
    @Test func theMacSaysClick() {
        #expect(!say("Tap to show your calendar").contains("Tap"))
        #expect(!say("Tap to show your calendar").contains("Toque"))
    }
    #endif

    @Test func everyTextIsTranslated() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/PainelWidgets")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url.appending(path: "Resources/Localizable.xcstrings"))) as? [String: Any]
        let strings = try #require(json?["strings"] as? [String: [String: Any]])
        for name in try FileManager.default.contentsOfDirectory(atPath: url.path) where name.hasSuffix(".swift") {
            let source = try String(contentsOf: url.appending(path: name), encoding: .utf8)
            for match in source.matches(of: /(?:say|text)\("([^"\\]+)"\)/) { #expect(strings[String(match.1)] != nil, "\(name): \(match.1)") }
        }
        for (key, entry) in strings {
            let languages = try #require(entry["localizations"] as? [String: Any])
            #expect(Set(languages.keys) == ["en", "pt-PT"], "\(key)")
        }
    }
}

@Suite struct AgendaTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Lisbon")!; return c }()
    private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }
    private func event(_ id: String, _ start: Date, _ end: Date, allDay: Bool = false) -> AgendaItem { AgendaItem(id: id, title: id, start: start, end: end, isAllDay: allDay) }

    @Test func finishedEventsLeaveAndTheRestIsGroupedByDay() {
        let days = Agenda.plan([
            event("amanhã", at(29, 9), at(29, 10)), event("acabou", at(28, 8), at(28, 9)), event("tarde", at(28, 18), at(28, 19)),
            event("a decorrer", at(28, 16), at(28, 18)), event("feriado", at(28), at(29), allDay: true), event("viagem", at(26, 9), at(30, 9)),
        ], now: at(28, 17), calendar: calendar)
        #expect(days.map(\.date) == [at(28), at(29)])
        #expect(days[0].items.map(\.id) == ["feriado", "viagem", "a decorrer", "tarde"])
    }

    @Test func lateRemindersStayInTodayAndUndatedComeLast() {
        let late = AgendaItem(id: "atrasado", title: "", start: at(20), isAllDay: true), today = AgendaItem(id: "hoje", title: "", start: at(28), isAllDay: true)
        let days = Agenda.plan([AgendaItem(id: "sem data", title: ""), today, late], now: at(28, 17), calendar: calendar)
        #expect(days.map { $0.items.map(\.id) } == [["atrasado", "hoje"], ["sem data"]])
        #expect(Agenda.isLate(late, now: at(28, 17), calendar: calendar))
        #expect(!Agenda.isLate(today, now: at(28, 17), calendar: calendar))
        #expect(!Agenda.isLate(event("reunião", at(28, 16), at(28, 18)), now: at(28, 17), calendar: calendar))
    }

    @Test(arguments: 2...9) func whatDoesNotFitIsCounted(lines: Int) {
        let days = Agenda.plan((0..<6).map { event("\($0)", at(28 + $0 / 3, 18 + $0 % 3), at(28 + $0 / 3, 19 + $0 % 3)) }, now: at(28, 17), calendar: calendar)
        let (shown, hidden) = Agenda.fit(days, lines: lines)
        #expect(shown.reduce(0) { $0 + $1.items.count + 1 } <= lines)
        #expect(shown.reduce(0) { $0 + $1.items.count } + hidden == 6)
        #expect(shown.allSatisfy { !$0.items.isEmpty })
    }
}

#if os(macOS)
/// Botões reais numa janela fora do ecrã, com cliques entregues só a essa janela.
@MainActor struct ButtonTargetTests {
    private final class OffscreenWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    private final class FirstMouseView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    @Test func smallButtonsAnswerInFortyFourPoints() async throws {
        var pressed: [String] = []
        let row = HStack(spacing: 36 * 0.3) {
            WidgetButton(symbol: "play.fill", label: "a", side: 36) { pressed.append("a") }
            WidgetButton(symbol: "pause.fill", label: "b", side: 36) { pressed.append("b") }
        }
        let window = OffscreenWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 200, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = FirstMouseView(rootView: row.frame(width: 200, height: 100))
        window.orderBack(nil)
        defer { window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        // Centros a 23,4 pontos do meio; os cantos do alvo ficam fora do círculo desenhado.
        let points = [CGPoint(x: 55.6, y: 71), CGPoint(x: 97.6, y: 29), CGPoint(x: 102.4, y: 71), CGPoint(x: 144.4, y: 29), CGPoint(x: 76.6, y: 80)]
        for point in points {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                try await Task.sleep(for: .milliseconds(80))
            }
        }
        #expect(pressed == ["a", "a", "b", "b"])
    }
}
#endif
