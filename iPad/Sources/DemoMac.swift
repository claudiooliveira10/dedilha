import Foundation
import PainelEditor
import PainelModel
import PainelStore
import PainelWidgets

/// Mac a fingir, só em memória, para experimentar o painel sem um Mac. O ecrã diz sempre que é uma demonstração.
@MainActor final class DemoMac {
    let session: PanelSession
    private var state = MacState()
    private var track = 1
    private static let length = 214.0
    private var clock: Task<Void, Never>?

    init() {
        // Temporizadores próprios: as peças têm os mesmos identificadores que as do painel inicial.
        let suite = "demonstracao"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        session = PanelSession(store: .demo(), data: WidgetData(defaults: UserDefaults(suiteName: suite) ?? .standard), catalog: MacCatalog(apps: Self.apps))
        state.volume = 0.5; state.isMuted = false; state.isMicMuted = false
        state.frontAppBundleID = "com.apple.Safari"; state.frontAppName = "Safari"
        let now = Date.now
        state.aiUsage = [AIUsage(service: .claude, windows: [.init(minutes: 300, used: 0.42, resetsAt: now + 9000), .init(minutes: 10_080, used: 0.31, resetsAt: now + 300_000)], readAt: now)]
        play(true)
        session.data.isConnected = true
        session.send = { [weak self] request, action in
            Task {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self else { return }
                self.simulate(action)
                self.session.received(.done, for: request)
            }
        }
        session.store.onLocalChange = { [weak session] _ in session?.deckChanged() }
        clock = Task { [weak self] in
            var second = 0.0
            while !Task.isCancelled, self != nil {
                self?.measure(at: second)
                second += 2
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    deinit { clock?.cancel() }

    private static let apps = [
        MacApp(bundleID: "com.apple.iCal", name: String(localized: "Calendar")), MacApp(bundleID: "com.apple.finder", name: "Finder"),
        MacApp(bundleID: "com.apple.mail", name: "Mail"), MacApp(bundleID: "com.apple.Notes", name: String(localized: "Notes")),
        MacApp(bundleID: "com.apple.Safari", name: "Safari"),
    ]

    private func measure(at second: Double) {
        let wave = (sin(second / 9) + sin(second / 3.7)) / 2
        state.stats = SystemStats(
            cpu: 0.28 + 0.16 * wave, memoryUsed: UInt64(9.6e9 + 6e8 * wave), memoryTotal: 17_179_869_184,
            bytesInPerSecond: 1.8e6 + 1.4e6 * wave, bytesOutPerSecond: 3.2e5 - 2.1e5 * wave, batteryLevel: 0.82, isCharging: false)
        if let song = state.nowPlaying, song.isPlaying, let position = song.position { play(true, from: (position + 2).truncatingRemainder(dividingBy: Self.length)) }
        session.data.mac = state
    }

    private func simulate(_ action: DeckAction) {
        switch action {
        case .openApp(let bundleID, let name): state.frontAppBundleID = bundleID; state.frontAppName = name
        case .media(.playPause): play(state.nowPlaying?.isPlaying != true)
        case .media(.next): track += 1; play(true, from: 0)
        case .media(.previous): track = max(1, track - 1); play(true, from: 0)
        case .volume(.up): state.volume = min(1, (state.volume ?? 0) + 0.0625); state.isMuted = false
        case .volume(.down): state.volume = max(0, (state.volume ?? 0) - 0.0625)
        case .volume(.toggleMute): state.isMuted?.toggle()
        case .volume(.set(let level)): state.volume = min(1, max(0, level)); state.isMuted = false
        case .toggleMicMute: state.isMicMuted?.toggle()
        case .toggleKeepAwake: state.keepsAwake.toggle()
        case .sequence(let steps): for step in steps { simulate(step.action) }
        case .none, .openURL, .openOnPad, .runShortcut, .copyText, .openScreenshotTool, .startScreenSaver, .openPage, .goBack: break
        }
        session.data.mac = state
    }

    private func play(_ isPlaying: Bool, from position: Double? = nil) {
        state.nowPlaying = NowPlaying(title: String(localized: "Example Song \(track)"), artist: String(localized: "Demonstration"), duration: Self.length,
                                      position: position ?? state.nowPlaying?.position ?? 42, isPlaying: isPlaying, playerBundleID: "com.apple.Music")
    }
}
