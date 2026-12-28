import Foundation

/// Horas por extenso, ao minuto, em português europeu ou inglês.
func timeInWords(hour: Int, minute: Int, portuguese: Bool) -> String {
    let next = (hour + 1) % 24
    return portuguese ? portugueseTime(hour, minute, next) : englishTime(hour, minute, next)
}

private func spelled(_ n: Int, _ id: String) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: id); f.numberStyle = .spellOut
    return f.string(from: n as NSNumber) ?? String(n)
}

private func portugueseTime(_ h: Int, _ m: Int, _ next: Int) -> String {
    func name(_ h: Int) -> String {
        switch h {
        case 0: "meia-noite"
        case 12: "meio-dia"
        case 1, 13: "uma"
        case 2, 14: "duas"
        default: spelled(h % 12, "pt_PT")
        }
    }
    func toward(_ h: Int) -> String {
        switch h {
        case 0, 1, 13: "para a \(name(h))"
        case 12: "para o meio-dia"
        default: "para as \(name(h))"
        }
    }
    func amount(_ m: Int) -> String { m == 15 ? "um quarto" : spelled(m, "pt_PT") }
    return switch m {
    case 0: h == 0 || h == 12 ? name(h) : "\(name(h)) em ponto"
    case 30: "\(name(h)) e \(h == 12 || h == 0 ? "trinta" : "meia")"
    case ..<30: "\(name(h)) e \(amount(m))"
    default: "\(amount(60 - m)) \(toward(next))"
    }
}

private func englishTime(_ h: Int, _ m: Int, _ next: Int) -> String {
    func name(_ h: Int) -> String { h == 0 ? "midnight" : h == 12 ? "noon" : spelled(h % 12, "en_GB") }
    func amount(_ m: Int) -> String {
        if m == 15 { return "quarter" }
        return m.isMultiple(of: 5) ? spelled(m, "en_GB") : spelled(m, "en_GB") + (m == 1 ? " minute" : " minutes")
    }
    return switch m {
    case 0: h == 0 || h == 12 ? name(h) : "\(name(h)) o’clock"
    case 30: "half past \(name(h))"
    case ..<30: "\(amount(m)) past \(name(h))"
    default: "\(amount(60 - m)) to \(name(next))"
    }
}

func inWords(_ n: Int) -> String {
    let f = NumberFormatter()
    f.locale = spokenLocale; f.numberStyle = .spellOut
    return f.string(from: n as NSNumber) ?? n.formatted()
}

func percentInWords(_ x: Double) -> String { say("\(inWords(Int((x * 100).rounded()))) percent") }

/// "4:05" ou "1:04:05"; com décimas, "4:05.3".
func clockText(_ seconds: TimeInterval, tenths: Bool = false) -> String {
    let t = max(0, seconds)
    let whole = Int(t + 0.001), h = whole / 3600, m = whole / 60 % 60, s = whole % 60
    var out = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    if tenths { out += (Locale.current.decimalSeparator ?? ".") + String(Int((t + 0.001) * 10) % 10) }
    return out
}

/// Duração arredondada, para mostradores por extenso.
func durationInWords(_ seconds: TimeInterval) -> String {
    let f = DateComponentsFormatter()
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = spokenLocale
    f.calendar = calendar
    f.unitsStyle = .spellOut; f.maximumUnitCount = 2
    f.allowedUnits = seconds >= 3600 ? [.hour, .minute] : seconds >= 60 ? [.minute] : [.second]
    return f.string(from: max(0, seconds)) ?? clockText(seconds)
}
