import Foundation
import Observation
import PainelModel

/// Local arredondado a 0,1° (cerca de 11 km): chega para o tempo e não revela a morada.
struct WeatherPlace: Hashable, Sendable {
    let latitude: Double, longitude: Double

    init?(_ options: [String: String]) {
        guard let lat = options[WidgetOption.latitude].flatMap(Double.init), let lon = options[WidgetOption.longitude].flatMap(Double.init),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        latitude = (lat * 10).rounded() / 10; longitude = (lon * 10).rounded() / 10
    }

    var key: String { "\(latitude),\(longitude)" }
    var url: URL {
        URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,weather_code,is_day&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=6")!
    }
}

struct WeatherReport: Codable, Equatable, Sendable {
    struct Day: Codable, Equatable, Sendable { var date: Date; var code: Int; var high: Double; var low: Double }
    var fetchedAt: Date
    var temperature: Double
    var code: Int
    var isDay: Bool
    /// Hoje e os dias seguintes, no calendário do local; `date` é a meia-noite UTC desse dia.
    var days: [Day]

    init(data: Data, fetchedAt: Date) throws {
        struct Reply: Decodable {
            struct Current: Decodable { var temperature_2m: Double; var weather_code: Int; var is_day: Int }
            struct Daily: Decodable { var time: [String]; var weather_code: [Int?]; var temperature_2m_max: [Double?]; var temperature_2m_min: [Double?] }
            var current: Current; var daily: Daily
        }
        let r = try JSONDecoder().decode(Reply.self, from: data)
        self.fetchedAt = fetchedAt
        temperature = r.current.temperature_2m; code = r.current.weather_code; isDay = r.current.is_day == 1
        let parts = zip(zip(r.daily.time, r.daily.weather_code), zip(r.daily.temperature_2m_max, r.daily.temperature_2m_min))
        days = parts.compactMap { a, b in
            guard let date = try? Date(a.0, strategy: .iso8601.year().month().day()), let code = a.1, let high = b.0, let low = b.1 else { return nil }
            return Day(date: date, code: code, high: high, low: low)
        }
    }
}

enum WeatherProblem: Equatable, Sendable { case offline, unavailable }

@MainActor @Observable final class WeatherStore {
    private(set) var reports: [String: WeatherReport]
    private(set) var problems: [String: WeatherProblem] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let load: @Sendable (URL) async throws -> Data

    static let refresh: TimeInterval = 30 * 60, retry: TimeInterval = 5 * 60
    /// Mais velho do que isto já não descreve o tempo de agora.
    static let expiry: TimeInterval = 6 * 3600
    private static let key = "widgets.weather"

    init(defaults: UserDefaults, load: @escaping @Sendable (URL) async throws -> Data = WeatherStore.download) {
        self.defaults = defaults; self.load = load
        reports = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: WeatherReport].self, from: $0) } ?? [:]
    }

    func report(_ place: WeatherPlace, now: Date = .now) -> WeatherReport? {
        reports[place.key].flatMap { now.timeIntervalSince($0.fetchedAt) < Self.expiry ? $0 : nil }
    }

    /// Mantém o local atualizado enquanto o widget estiver à vista.
    func follow(_ place: WeatherPlace) async {
        while !Task.isCancelled {
            await update(place)
            let age = reports[place.key].map { Date.now.timeIntervalSince($0.fetchedAt) } ?? .infinity
            let wait = problems[place.key] == nil ? max(60, Self.refresh - age) : Self.retry
            try? await Task.sleep(for: .seconds(wait))
        }
    }

    func update(_ place: WeatherPlace, force: Bool = false, now: Date = .now) async {
        let key = place.key
        if !force, let last = reports[key], abs(now.timeIntervalSince(last.fetchedAt)) < Self.refresh { return }
        guard inFlight.insert(key).inserted else { return }
        defer { inFlight.remove(key) }
        do {
            let new = try WeatherReport(data: await load(place.url), fetchedAt: now)
            reports = reports.filter { now.timeIntervalSince($0.value.fetchedAt) < Self.expiry }
            reports[key] = new
            problems[key] = nil
            if let data = try? JSONEncoder().encode(reports) { defaults.set(data, forKey: Self.key) }
        } catch let error where error is CancellationError || (error as? URLError)?.code == .cancelled {
            // O widget saiu do ecrã: não é uma falha.
        } catch {
            let offline: [URLError.Code] = [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff]
            problems[key] = (error as? URLError).map { offline.contains($0.code) } == true ? .offline : .unavailable
        }
    }

    nonisolated static func download(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// Sem cookies nem cache em disco.
    private nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()
}

/// Cidade encontrada pelo nome. O editor junta `options` às opções do widget de meteorologia ou relógio mundial.
public struct City: Sendable, Hashable, Identifiable, Decodable {
    public let id: Int
    public let name: String
    public let region: String?
    public let country: String?
    public let timeZone: String?
    let latitude: Double, longitude: Double

    enum CodingKeys: String, CodingKey { case id, name, region = "admin1", country, timeZone = "timezone", latitude, longitude }

    public var options: [String: String] {
        var o = [WidgetOption.city: name, WidgetOption.latitude: String(format: "%.1f", latitude), WidgetOption.longitude: String(format: "%.1f", longitude)]
        o[WidgetOption.timeZone] = timeZone
        return o
    }

    /// Procura no serviço da Open-Meteo (nomes da GeoNames). Lista vazia = nada encontrado; erro = sem rede ou serviço em baixo.
    public static func find(_ name: String) async throws -> [City] {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count > 1 else { return [] }
        var url = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        url.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "12"),
                          .init(name: "language", value: spokenLocale.language.languageCode?.identifier ?? "en")]
        return try decode(await WeatherStore.download(url.url!))
    }

    static func decode(_ data: Data) throws -> [City] {
        struct Reply: Decodable { var results: [City]? }
        return try JSONDecoder().decode(Reply.self, from: data).results ?? []
    }
}

/// Códigos WMO usados pela Open-Meteo.
struct Sky {
    let code: Int, isDay: Bool

    var symbol: String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51, 53, 55: "cloud.drizzle.fill"
        case 56, 57, 66, 67: "cloud.sleet.fill"
        case 61, 63, 80, 81: "cloud.rain.fill"
        case 65, 82: "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: "cloud.snow.fill"
        case 95, 96, 99: "cloud.bolt.rain.fill"
        default: "questionmark.circle"
        }
    }

    var name: String {
        switch code {
        case 0: say("Clear sky")
        case 1, 2: say("Partly cloudy")
        case 3: say("Overcast")
        case 45, 48: say("Fog")
        case 51, 53, 55: say("Drizzle")
        case 56, 57, 66, 67: say("Freezing rain")
        case 61, 63, 65: say("Rain")
        case 80, 81, 82: say("Showers")
        case 71, 73, 75, 77, 85, 86: say("Snow")
        case 95, 96, 99: say("Thunderstorm")
        default: say("Unknown weather")
        }
    }
}
