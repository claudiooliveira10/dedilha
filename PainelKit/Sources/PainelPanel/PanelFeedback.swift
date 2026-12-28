import Observation
import PainelModel
import PainelThemes
import SwiftUI

/// Aviso no fundo do painel: o que aconteceu e o que fazer.
struct PanelNotice: Hashable {
    var symbol = "exclamationmark.triangle.fill"
    let title: String, advice: String
    var action: Action?

    enum Action {
        case undo, connectMac
        var title: String { self == .undo ? text("Undo") : text("Connect a Mac") }
    }
}

/// Resultados que as teclas estão a mostrar. Cada um desaparece ao fim de algum tempo.
@MainActor @Observable final class PanelFeedback {
    private(set) var shown: [UUID: ActionOutcome] = [:]
    private(set) var notice: PanelNotice?
    @ObservationIgnored private var expiries: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var noticeExpiry: Task<Void, Never>?
    @ObservationIgnored private let lifetime: (ActionOutcome) -> Duration

    init(lifetime: @escaping (ActionOutcome) -> Duration = \.shownFor) { self.lifetime = lifetime }

    /// Mostra só o que mudou, para um resultado antigo não reaparecer.
    func update(from old: [UUID: ActionOutcome], to new: [UUID: ActionOutcome]) {
        for id in old.keys where new[id] == nil { clear(id) }
        for (id, outcome) in new where old[id] != outcome { show(outcome, on: id) }
    }

    /// `notice` substitui o aviso próprio do resultado.
    func show(_ outcome: ActionOutcome, on id: UUID, notice: PanelNotice? = nil) {
        clear(id)
        shown[id] = outcome
        let time = lifetime(outcome)
        expiries[id] = Task { [weak self] in
            try? await Task.sleep(for: time)
            if !Task.isCancelled { self?.clear(id) }
        }
        if let notice = notice ?? outcome.notice { tell(notice) }
    }

    func clear(_ id: UUID) {
        expiries.removeValue(forKey: id)?.cancel()
        shown[id] = nil
    }

    func tell(_ notice: PanelNotice) {
        self.notice = notice
        AccessibilityNotification.Announcement("\(notice.title). \(notice.advice)").post()
        noticeExpiry?.cancel()
        noticeExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(notice.action == nil ? 7 : 12))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    func dismissNotice() {
        noticeExpiry?.cancel()
        notice = nil
    }
}

extension ActionOutcome {
    var status: KeyStatus {
        switch self {
        case .done: .done
        case .running: .running
        case .needsPermission: .warning
        case .failed: .failed
        }
    }

    /// Um atalho aberto na app Atalhos nunca diz que acabou: ao fim de dois minutos a tecla volta ao normal, sem dizer "feito".
    var shownFor: Duration {
        switch self {
        case .done: .seconds(1.4)
        case .running: .seconds(120)
        case .needsPermission, .failed: .seconds(6)
        }
    }

    /// Ocupa o lugar do título da tecla.
    var caption: String? {
        switch self {
        case .done, .running: nil
        case .needsPermission: text("Needs permission")
        case .failed(let failure): failure.title
        }
    }

    var notice: PanelNotice? {
        switch self {
        case .done, .running: nil
        case .needsPermission(let kind):
            PanelNotice(symbol: "hand.raised.fill", title: text("Permission needed on the Mac"), advice: kind.advice)
        case .failed(let failure): PanelNotice(symbol: failure == .notConnected ? "wifi.slash" : "xmark.octagon.fill", title: failure.title, advice: failure.advice)
        }
    }
}

private extension PermissionKind {
    var advice: String {
        let app = switch self { case .automationShortcuts: text("Shortcuts"); case .automationMusic: text("Music"); case .automationSpotify: "Spotify" }
        return text("On the Mac, open System Settings › Privacy & Security › Automation and allow \(app).")
    }
}

private extension ActionFailure {
    var title: String {
        switch self {
        case .notConnected: text("Not connected")
        case .appNotFound: text("App not found")
        case .cancelled: text("Cancelled on the Mac")
        case .invalidURL: text("Invalid address")
        case .shortcutNotFound: text("Shortcut not found")
        case .noPlayer: text("Nothing playing")
        case .unsupportedDevice: text("Not supported")
        case .timedOut: text("No answer")
        case .unknown: text("Didn’t work")
        }
    }

    var advice: String {
        switch self {
        case .notConnected: text("Nothing was sent. Open the app on the Mac and check that both devices are on the same network.")
        case .appNotFound: text("This app isn’t installed on the Mac. Edit the key to choose another.")
        case .cancelled: text("The request was refused on the Mac.")
        case .invalidURL: text("The Mac didn’t open this address. Edit the key to correct it.")
        case .shortcutNotFound: text("The shortcut may have been renamed or deleted. Edit the key to choose another.")
        case .noPlayer: text("Open Music or Spotify on the Mac and try again.")
        case .unsupportedDevice: text("The Mac’s current sound device doesn’t allow this. Choose another in Sound settings.")
        case .timedOut: text("The Mac took too long to answer. Check there whether the action finished.")
        case .unknown: text("The Mac couldn’t finish this action. Try again.")
        }
    }
}

func text(_ key: String.LocalizationValue) -> String { String(localized: key, bundle: .module) }
