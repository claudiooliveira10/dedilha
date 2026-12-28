import Foundation
import PainelModel

public extension WidgetKind {
    var title: LocalizedStringResource {
        switch self {
        case .clock: text("Clock")
        case .worldClock: text("World clock")
        case .date: text("Date")
        case .weather: text("Weather")
        case .timer: text("Timer")
        case .stopwatch: text("Stopwatch")
        case .pomodoro: text("Pomodoro")
        case .nowPlaying: text("Now playing")
        case .volume: text("Volume")
        case .micLevelMute: text("Microphone")
        case .cpu: text("Processor")
        case .memory: text("Memory")
        case .network: text("Network")
        case .battery: text("Mac battery")
        case .frontApp: text("Active app")
        case .note: text("Note")
        case .photo: text("Photos")
        case .agenda: text("Appointments")
        case .reminders: text("Reminders")
        case .aiUsage: text("AI usage")
        }
    }

    var symbol: String {
        switch self {
        case .clock: "clock"
        case .worldClock: "globe"
        case .date: "calendar"
        case .weather: "cloud.sun"
        case .timer: "timer"
        case .stopwatch: "stopwatch"
        case .pomodoro: "brain.head.profile"
        case .nowPlaying: "music.note"
        case .volume: "speaker.wave.2"
        case .micLevelMute: "mic"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "arrow.up.arrow.down"
        case .battery: "battery.75percent"
        case .frontApp: "macwindow"
        case .note: "note.text"
        case .photo: "photo.on.rectangle"
        case .agenda: "calendar.badge.clock"
        case .reminders: "checklist"
        case .aiUsage: "gauge.with.needle"
        }
    }

    var needsMac: Bool {
        switch self {
        case .nowPlaying, .volume, .micLevelMute, .cpu, .memory, .network, .battery, .frontApp, .aiUsage: true
        case .clock, .worldClock, .date, .weather, .timer, .stopwatch, .pomodoro, .note, .photo, .agenda, .reminders: false
        }
    }

    var defaultSize: (width: Int, height: Int) {
        switch self {
        case .clock, .date, .timer, .pomodoro, .volume, .note, .photo: (2, 2)
        case .weather, .nowPlaying, .agenda, .reminders, .aiUsage: (3, 2)
        case .stopwatch, .network, .frontApp: (2, 1)
        case .worldClock, .micLevelMute, .cpu, .memory, .battery: (1, 1)
        }
    }

    /// Chaves de `WidgetOption` que este widget lê.
    var editableOptions: [String] {
        switch self {
        case .clock: [WidgetOption.uses24h, WidgetOption.showsSeconds]
        case .worldClock: [WidgetOption.timeZone, WidgetOption.title, WidgetOption.uses24h]
        case .weather: [WidgetOption.city]
        case .timer: [WidgetOption.minutes, WidgetOption.title]
        case .stopwatch, .agenda, .reminders: [WidgetOption.title]
        case .pomodoro: [WidgetOption.minutes, WidgetOption.breakMinutes, WidgetOption.title]
        case .note: [WidgetOption.title, WidgetOption.text]
        case .photo: [WidgetOption.photos]
        case .date, .nowPlaying, .volume, .micLevelMute, .cpu, .memory, .network, .battery, .frontApp, .aiUsage: []
        }
    }

    /// Verdadeiro se o mostrador do tema (ou a variante escolhida) altera este widget.
    var usesFace: Bool {
        switch self {
        case .micLevelMute, .frontApp, .note, .photo, .agenda, .reminders: false
        default: true
        }
    }
}

public extension WidgetFace {
    var title: LocalizedStringResource {
        switch self {
        case .ampulheta: text("Hourglass")
        case .analogico: text("Hands")
        case .anel: text("Ring")
        case .arco: text("Arc")
        case .barra: text("Bar")
        case .blocos: text("Blocks")
        case .digital: text("Digits")
        case .nivel: text("Level")
        case .onda: text("Wave")
        case .orbita: text("Orbit")
        case .palavras: text("Words")
        case .petalas: text("Petals")
        case .regua: text("Ruler")
        }
    }
}

public extension WidgetTile {
    /// Mostrador da `variant`: 0 = o do tema; n = `WidgetFace.allCases[n - 1]`.
    func face(theme: Theme) -> WidgetFace {
        WidgetFace.allCases.indices.contains(variant - 1) ? WidgetFace.allCases[variant - 1] : theme.widgetFace
    }
}

extension WidgetTile {
    /// "true" ou "false"; outro valor ou ausência = `nil`.
    func flag(_ key: String) -> Bool? { options[key].flatMap(Bool.init) }

    func minutes(_ key: String, default value: Double) -> TimeInterval {
        let n = options[key].flatMap(Double.init) ?? value
        return (n.isFinite && n > 0 ? min(n, 24 * 60) : value) * 60
    }

    /// Nome dado pelo utilizador; vazio conta como ausente.
    func option(_ key: String) -> String? {
        let t = options[key]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return t?.isEmpty == false ? t : nil
    }

    var name: String { option(WidgetOption.title) ?? String(localized: kind.title) }
}

func text(_ key: String.LocalizationValue) -> LocalizedStringResource {
    LocalizedStringResource(key, bundle: .atURL(Bundle.module.bundleURL))
}

func say(_ key: String.LocalizationValue) -> String { String(localized: key, bundle: .module) }

/// Língua em que a app está a escrever, que pode não ser a da região.
var spokenLocale: Locale { Locale(identifier: Bundle.module.preferredLocalizations.first ?? "en") }
