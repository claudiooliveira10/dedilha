#if os(macOS)
import Foundation
import PainelModel

/// Lê os limites que as ferramentas de IA deixam escritos neste Mac. Nunca lê credenciais nem conversas para fora daqui.
public enum AIUsageReader {
    /// Nome do ficheiro que a linha de estado do Claude Code escreve.
    static let claudeFile = "limites.json"

    /// `folder`: para o Codex, `~/.codex/sessions`; para o Claude, a pasta onde a linha de estado escreve.
    public static func read(_ service: AIUsage.Service, in folder: URL) -> AIUsage? {
        switch service {
        case .claude: claude(folder.appending(path: claudeFile))
        case .codex: codex(folder)
        }
    }

    /// Quando mudou alguma coisa pela última vez: evita ler os ficheiros outra vez sem necessidade.
    public static func lastChange(_ service: AIUsage.Service, in folder: URL) -> Date? {
        switch service {
        case .claude: modified(folder.appending(path: claudeFile))
        case .codex: sessions(folder).map(\.1).max()
        }
    }

    // MARK: Respostas pedidas na hora

    /// O que `claude -p "/usage"` escreve. `nil` se não trouxer valores, ou se só repetir os últimos conhecidos.
    public static func claudeAnswer(_ text: String, at now: Date) -> AIUsage? {
        guard !text.localizedCaseInsensitiveContains("last-known") else { return nil }
        let windows = [(300, "Current session:"), (10_080, "Current week (all models):")].compactMap { minutes, title -> AIUsage.Window? in
            guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix(title) }),
                  let percent = line.firstMatch(of: /(\d+(?:\.\d+)?)% used/).flatMap({ Double($0.1) }) else { return nil }
            // Sem uso não há data de renovação.
            guard let reset = resetDate(line, after: now) ?? (percent == 0 ? now + Double(minutes) * 60 : nil) else { return nil }
            return .init(minutes: minutes, used: percent / 100, resetsAt: reset)
        }
        return windows.isEmpty ? nil : AIUsage(service: .claude, windows: windows, readAt: now)
    }

    /// Por exemplo, "resets Dec 29 at 6:30pm (Europe/Lisbon)" ou "resets 6:30pm (Europe/Lisbon)".
    private static func resetDate(_ line: Substring, after now: Date) -> Date? {
        guard let match = line.firstMatch(of: /resets (?:([A-Z][a-z]{2}) (\d+)(?:,| at) )?(\d+)(?::(\d+))?(am|pm) \(([^)]+)\)/),
              let zone = TimeZone(identifier: String(match.6)), let hour = Int(match.3) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var parts = DateComponents(hour: hour % 12 + (match.5 == "pm" ? 12 : 0), minute: match.4.flatMap { Int($0) } ?? 0)
        if let name = match.1, let day = match.2 {
            guard let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"].firstIndex(of: String(name)) else { return nil }
            parts.month = month + 1
            parts.day = Int(day)
        }
        // Um minuto de folga: o serviço arredonda a hora.
        return calendar.nextDate(after: now - 60, matching: parts, matchingPolicy: .nextTime)
    }

    /// A resposta do Codex a `account/rateLimits/read`, entre as outras linhas que ele escreve.
    public static func codexAnswer(_ text: String, at now: Date) -> AIUsage? {
        struct Reply: Decodable { var result: Result }
        struct Result: Decodable { var rateLimits: Limits }
        struct Limits: Decodable { var primary: Limit?, secondary: Limit? }
        struct Limit: Decodable { var usedPercent: Double, windowDurationMins: Int?, resetsAt: Double? }
        for line in text.split(separator: "\n") {
            guard let limits = try? JSONDecoder().decode(Reply.self, from: Data(line.utf8)).result.rateLimits else { continue }
            let windows = [limits.primary, limits.secondary].compactMap { limit -> AIUsage.Window? in
                guard let limit, let minutes = limit.windowDurationMins, let reset = limit.resetsAt else { return nil }
                return window(minutes, limit.usedPercent, reset)
            }
            return windows.isEmpty ? nil : AIUsage(service: .codex, windows: windows, readAt: now)
        }
        return nil
    }

    // MARK: Claude

    private struct ClaudeStatus: Decodable {
        struct Limits: Decodable { var five_hour: Limit?, seven_day: Limit? }
        struct Limit: Decodable { var used_percentage: Double, resets_at: Double }
        var rate_limits: Limits
    }

    private static func claude(_ file: URL) -> AIUsage? {
        guard let data = try? Data(contentsOf: file), let limits = try? JSONDecoder().decode(ClaudeStatus.self, from: data).rate_limits,
              let date = modified(file) else { return nil }
        let windows = [(300, limits.five_hour), (10_080, limits.seven_day)].compactMap { minutes, limit in limit.map { window(minutes, $0.used_percentage, $0.resets_at) } }
        return windows.isEmpty ? nil : AIUsage(service: .claude, windows: windows, readAt: date)
    }

    // MARK: Codex

    private struct CodexLine: Decodable {
        struct Payload: Decodable { var rate_limits: Limits? }
        struct Limits: Decodable { var limit_id: String?, primary: Limit?, secondary: Limit? }
        struct Limit: Decodable { var used_percent: Double, window_minutes: Int, resets_at: Double }
        var timestamp: String, payload: Payload
    }

    private static func codex(_ folder: URL) -> AIUsage? {
        // As sessões mais recentes; uma acabada de abrir pode ainda não ter limites.
        return sessions(folder).sorted { $0.1 > $1.1 }.prefix(5).compactMap { lastCodexLimits($0.0) }.max { $0.readAt < $1.readAt }
    }

    private static func sessions(_ folder: URL) -> [(URL, Date)] {
        FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" }.compactMap { file in modified(file).map { (file, $0) } } ?? []
    }

    private static func lastCodexLimits(_ file: URL) -> AIUsage? {
        guard let handle = try? FileHandle(forReadingFrom: file), let end = try? handle.seekToEnd() else { return nil }
        defer { try? handle.close() }
        // Só o fim do ficheiro: uma sessão pode ter dezenas de megabytes.
        guard (try? handle.seek(toOffset: end - min(end, 1_000_000))) != nil, let tail = try? handle.readToEnd() else { return nil }
        let mark = Data("\"rate_limits\"".utf8)
        for line in tail.split(separator: UInt8(ascii: "\n")).reversed() where line.range(of: mark) != nil {
            guard let entry = try? JSONDecoder().decode(CodexLine.self, from: line), let limits = entry.payload.rate_limits, limits.limit_id ?? "codex" == "codex",
                  let date = try? Date(entry.timestamp, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) else { continue }
            let windows = [limits.primary, limits.secondary].compactMap(\.self).map { window($0.window_minutes, $0.used_percent, $0.resets_at) }
            if !windows.isEmpty { return AIUsage(service: .codex, windows: windows, readAt: date) }
        }
        return nil
    }

    private static func window(_ minutes: Int, _ percent: Double, _ reset: Double) -> AIUsage.Window {
        .init(minutes: minutes, used: percent / 100, resetsAt: Date(timeIntervalSince1970: reset))
    }

    private static func modified(_ file: URL) -> Date? { try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
}
#endif
