import Foundation
import Observation
import PainelModel
import PainelThemes
import SwiftUI

/// Dados partilhados por todos os widgets de um painel. A app põe-no no ambiente: `.environment(data)`.
@MainActor @Observable public final class WidgetData {
    /// Último estado recebido do Mac. Só se mostra com `isConnected`.
    public var mac: MacState? { didSet { record() } }
    public var isConnected = false { didSet { if !isConnected { history = [] } } }
    public var perform: (DeckAction) -> Void = { _ in }
    /// Deve ler um valor observável da app, para o widget se redesenhar quando a imagem chega do outro aparelho.
    public var assets: (AssetKey) -> Data? = { _ in nil }

    let timers: TimerStore
    let weather: WeatherStore
    let agenda = AgendaStore()
    /// Amostras recentes, da mais antiga para a mais nova.
    private(set) var history: [SystemStats] = []

    static let historyLength = 40

    /// `defaults` guarda temporizadores e a última meteorologia, só neste aparelho.
    public init(defaults: UserDefaults = .standard) {
        timers = TimerStore(defaults: defaults)
        weather = WeatherStore(defaults: defaults)
        timers.onMark = Self.chime
    }

    /// Pára os temporizadores de widgets que já não existem. Chamar depois de carregar ou apagar.
    public func keepTimers(_ ids: Set<UUID>) { timers.keep(ids) }

    /// Estado do Mac, ou `nil` se não há ligação: nunca mostrar valores antigos como atuais.
    var liveMac: MacState? { isConnected ? mac : nil }

    private func record() {
        guard let stats = mac?.stats, stats != history.last else { return }
        history.append(stats)
        history.removeFirst(max(0, history.count - Self.historyLength))
    }

    /// Três toques de sino. No iPad respeita o modo silencioso.
    private static func chime() {
        var sound = ThemeOverrides()
        sound.sound = .sino; sound.soundEnabled = true; sound.hapticsEnabled = false
        let theme = resolveTheme(ThemeSelection(themeID: ThemeCatalog.defaultThemeID, overrides: sound), custom: [], scheme: .light, increasedContrast: false)
        Task {
            for _ in 0..<3 {
                KeyFeedback.shared.press(theme, sound)
                try? await Task.sleep(for: .milliseconds(450))
            }
        }
    }
}
