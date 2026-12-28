#if os(macOS)
import Foundation
import Observation
import PainelModel

/// Resposta à pergunta sobre um endereço que abre outra app.
public enum AddressAnswer: Sendable { case no, once, always }

/// Executa as ações no Mac e mantém `state` atualizado entre `start()` e `stop()`.
@MainActor @Observable public final class MacController {
    public private(set) var state = MacState()

    /// Pergunta no Mac se pode abrir um endereço que não é web nem correio (por exemplo `zoommtg:`).
    /// Sem resposta afirmativa, ou sem esta função, o endereço não se abre.
    @ObservationIgnored public var confirmURL: ((URL) async -> AddressAnswer)?
    /// Esquemas a que se respondeu `always`. Os proibidos são recusados antes de se olhar para aqui.
    public var allowedSchemes: Set<String> = []
    /// Ler os números do sistema e a posição da faixa de tempos a tempos. Desligar quando ninguém os vê; o resto do estado chega por avisos.
    @ObservationIgnored public var isSampling = true { didSet { if isSampling != oldValue { updateSampling() } } }

    /// Entrega um comando ao navegador que está a tocar; falso se já não houver nenhum.
    @ObservationIgnored public var browserCommand: ((MediaCommand) -> Bool)?

    static let shortcutsHelper = "com.apple.shortcuts.events"
    static let shortcutDeadline: TimeInterval = 15 * 60

    @ObservationIgnored private let workspace: any Workspace
    @ObservationIgnored private let audioHardware: any AudioHardware
    @ObservationIgnored private let audio: AudioControl
    @ObservationIgnored private let scripts: any ScriptSending
    @ObservationIgnored private let power: any PowerAssertion
    @ObservationIgnored private let statsReader: any StatsReader
    @ObservationIgnored private let interval: Duration
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var sampling: Task<Void, Never>?
    @ObservationIgnored private var playerRead: Task<Void, Never>?
    /// Muda a cada `stop()`, para as sequências a meio não continuarem.
    @ObservationIgnored private var session = 0
    /// Posição conhecida da faixa e quando foi lida, para a avançar sem perguntar ao leitor.
    @ObservationIgnored private var positionAnchor: (position: Double, time: ContinuousClock.Instant)?

    public convenience init() {
        self.init(workspace: SystemWorkspace(), audio: CoreAudioHardware(), scripts: SystemScriptSender(), power: SystemPowerAssertion(), stats: SystemStatsReader())
    }

    init(workspace: any Workspace, audio: any AudioHardware, scripts: any ScriptSending, power: any PowerAssertion, stats: any StatsReader, interval: Duration = .seconds(2)) {
        self.workspace = workspace
        self.audioHardware = audio
        self.audio = AudioControl(audio)
        self.scripts = scripts
        self.power = power
        self.statsReader = stats
        self.interval = interval
    }

    // MARK: Observação

    public func start() {
        guard !isStarted else { return }
        isStarted = true
        audioHardware.observe { [weak self] in self?.refreshAudio() }
        workspace.observe { [weak self] in self?.handle($0) }
        refreshAudio()
        setFrontApp(workspace.frontApp)
        readRunningPlayer()
        updateSampling()
    }

    private func updateSampling() {
        guard isStarted, isSampling else {
            sampling?.cancel()
            sampling = nil
            state.stats = nil
            return
        }
        guard sampling == nil else { return }
        advancePosition(readingPlayer: true)
        sampling = Task { [weak self, statsReader, interval] in
            var last = statsReader.read()
            var tick = 0
            while (try? await Task.sleep(for: interval)) != nil {
                guard let self else { return }
                let reading = statsReader.read()
                let stats = if let reading, let last { reading.stats(since: last) } else { SystemStats?.none }
                if state.stats != stats { state.stats = stats }
                last = reading
                tick += 1
                advancePosition(readingPlayer: tick.isMultiple(of: 5))
            }
        }
    }

    /// Para tudo e volta a deixar o Mac adormecer.
    public func stop() {
        session += 1
        isStarted = false
        updateSampling()
        playerRead?.cancel()
        playerRead = nil
        audioHardware.stopObserving()
        workspace.stopObserving()
        power.release()
        positionAnchor = nil
        state = MacState()
    }

    private func refreshAudio() {
        var new = state
        new.volume = audio.volume
        new.isMuted = audio.isMuted(.output)
        new.isMicMuted = audio.isMuted(.input)
        if new != state { state = new }
    }

    private func handle(_ event: WorkspaceEvent) {
        switch event {
        case .frontApp(let app): setFrontApp(app)
        case .terminated(let id): if state.nowPlaying?.playerBundleID == id { setNowPlaying(nil) }
        case .player(let notice): handle(notice)
        }
    }

    private func setFrontApp(_ app: MacApp?) {
        guard state.frontAppBundleID != app?.bundleID || state.frontAppName != app?.name else { return }
        state.frontAppBundleID = app?.bundleID
        state.frontAppName = app?.name
    }

    /// Limites de IA lidos pela app; `nil` = desligado.
    public func setAIUsage(_ usage: [AIUsage]?) {
        if state.aiUsage != usage { state.aiUsage = usage }
    }

    // MARK: A tocar agora

    private func handle(_ notice: PlayerNotice) {
        guard workspace.isRunning(notice.player.rawValue) else { return }
        // Um leitor parado ou em pausa não tapa outro que está a tocar.
        if let current = state.nowPlaying, current.isPlaying, current.playerBundleID != notice.player.rawValue, notice.track?.isPlaying != true { return }
        setNowPlaying(notice.track)
        if notice.track != nil, notice.track?.position == nil { readPosition(notice.player) }
    }

    /// O que toca num navegador, segundo a extensão; `nil` = nada.
    public func setBrowserTrack(_ track: NowPlaying?) {
        let current = state.nowPlaying, isBrowser = current.map { Player(rawValue: $0.playerBundleID) == nil } ?? false
        guard let track else {
            if isBrowser { setNowPlaying(nil); readRunningPlayer() }
            return
        }
        if let current, current.isPlaying, !isBrowser, !track.isPlaying { return }
        setNowPlaying(track)
    }

    private func setNowPlaying(_ track: NowPlaying?) {
        positionAnchor = track?.position.map { ($0, .now) }
        if state.nowPlaying != track { state.nowPlaying = track }
    }

    private func advancePosition(readingPlayer: Bool) {
        guard var track = state.nowPlaying, track.isPlaying else { return }
        if readingPlayer, let player = Player(rawValue: track.playerBundleID) { readPosition(player) }
        guard let anchor = positionAnchor else { return }
        track.position = min(anchor.position + (ContinuousClock.now - anchor.time) / .seconds(1), track.duration ?? .infinity)
        if state.nowPlaying != track { state.nowPlaying = track }
    }

    /// Só pergunta ao leitor se a permissão já existe: observar nunca faz aparecer um pedido.
    private func readPosition(_ player: Player) {
        playerRead?.cancel()
        playerRead = Task { [weak self, scripts] in
            guard await scripts.permission(for: player.rawValue, ask: false) == .granted,
                  let position = await player.position(using: scripts), position >= 0, !Task.isCancelled,
                  let self, var track = state.nowPlaying, track.playerBundleID == player.rawValue else { return }
            track.position = position
            setNowPlaying(track)
        }
    }

    private func readRunningPlayer() {
        let running = Player.allCases.filter { workspace.isRunning($0.rawValue) }
        playerRead?.cancel()
        playerRead = Task { [weak self, scripts] in
            for player in running where await scripts.permission(for: player.rawValue, ask: false) == .granted {
                guard let track = await player.nowPlaying(using: scripts), !Task.isCancelled, let self else { continue }
                handle(PlayerNotice(player: player, track: track))
            }
        }
    }

    // MARK: Permissões

    public func permission(_ kind: PermissionKind) async -> PermissionStatus {
        await scripts.permission(for: Self.target(of: kind), ask: false)
    }

    /// Mostra o pedido do sistema, se ainda não foi respondido. A Música e o Spotify têm de estar abertos.
    public func requestPermission(_ kind: PermissionKind) async -> PermissionStatus {
        if kind == .automationShortcuts { _ = await launchShortcutsHelper() }
        let status = await scripts.permission(for: Self.target(of: kind), ask: true)
        if status == .granted, kind != .automationShortcuts, isStarted, state.nowPlaying == nil { readRunningPlayer() }
        return status
    }

    private static func target(of kind: PermissionKind) -> String {
        switch kind {
        case .automationShortcuts: shortcutsHelper
        case .automationMusic: Player.music.rawValue
        case .automationSpotify: Player.spotify.rawValue
        }
    }

    // MARK: Catálogo

    /// A lista de atalhos vem vazia enquanto não houver permissão; usar `requestPermission(.automationShortcuts)`.
    public func catalog() async -> (apps: [MacApp], shortcuts: [String]) {
        async let apps = AppCatalog.apps(in: AppCatalog.folders, extra: AppCatalog.otherApps())
        let names = await shortcutNames()
        return (await apps, names)
    }

    func shortcutNames() async -> [String] {
        guard await launchShortcutsHelper(), await permission(.automationShortcuts) == .granted,
              case .texts(let names)? = try? await scripts.send(.get(.property("pnam", of: .every("srct")), from: Self.shortcutsHelper), timeout: 20) else { return [] }
        return Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func icon(bundleID: String, size: Int) -> Data? {
        guard Validation.isBundleID(bundleID), let url = workspace.appURL(bundleID) else { return nil }
        return AppCatalog.icon(of: url, size: size)
    }

    /// O mesmo que `icon`, desenhado fora do ecrã principal: muitos pedidos seguidos não atrasam as teclas.
    public func renderIcon(bundleID: String, size: Int) async -> Data? {
        guard Validation.isBundleID(bundleID), let url = workspace.appURL(bundleID) else { return nil }
        return await AppCatalog.renderIcon(of: url, size: size)
    }

    // MARK: Ações

    /// Devolve o resultado final. `onRunning` é chamado uma vez se a ação passar de um segundo.
    /// Um resultado `.running` quer dizer que a ação foi entregue à app Atalhos, que não informa quando acaba.
    /// `openPage`, `goBack` e `openOnPad` são do aparelho que mostra o painel: aqui não fazem nada.
    public func perform(_ a: DeckAction, onRunning: (() -> Void)? = nil) async -> ActionOutcome {
        guard Validation.stepCount(a) <= Validation.maxSteps else { return .failed(.unknown) }
        let notice = onRunning.map { report in
            Task {
                try await Task.sleep(for: .seconds(1))
                try Task.checkCancellation()
                report()
            }
        }
        defer { notice?.cancel() }
        return await run(a)
    }

    private func run(_ action: DeckAction) async -> ActionOutcome {
        switch action {
        case .none, .openPage, .goBack, .openOnPad: return .done
        case .openApp(let bundleID, _): return await openApp(bundleID)
        case .openURL(let text): return await openURL(text)
        case .runShortcut(let name, let input): return await runShortcut(name, input: input)
        case .media(let command): return await media(command)
        case .volume(let command):
            defer { refreshAudio() }
            return audio.perform(command)
        case .toggleMicMute:
            defer { refreshAudio() }
            return audio.toggleMute(.input)
        case .copyText(let text):
            guard !text.isEmpty, text.utf8.count <= Validation.maxText else { return .failed(.unknown) }
            return workspace.copy(text) ? .done : .failed(.unknown)
        case .toggleKeepAwake: return toggleKeepAwake()
        case .openScreenshotTool: return await openApp("com.apple.screenshot.launcher")
        case .startScreenSaver: return await openApp("com.apple.ScreenSaver.Engine")
        case .sequence(let steps): return await runSequence(steps)
        }
    }

    private func openApp(_ bundleID: String) async -> ActionOutcome {
        guard Validation.isBundleID(bundleID), let url = workspace.appURL(bundleID) else { return .failed(.appNotFound) }
        return await workspace.openApp(at: url, inBackground: false) ? .done : .failed(.unknown)
    }

    private func openURL(_ text: String) async -> ActionOutcome {
        switch Validation.url(text) {
        case .reject: return .failed(.invalidURL)
        case .open(let url): return await workspace.open(url) ? .done : .failed(.unknown)
        case .confirm(let url):
            let scheme = url.scheme?.lowercased() ?? ""
            if !allowedSchemes.contains(scheme) {
                switch await confirmURL?(url) ?? .no {
                case .no: return .failed(.cancelled)
                case .once: break
                case .always: allowedSchemes.insert(scheme)
                }
            }
            return await workspace.open(url) ? .done : .failed(.unknown)
        }
    }

    private func toggleKeepAwake() -> ActionOutcome {
        if state.keepsAwake {
            power.release()
        } else if !power.hold() {
            return .failed(.unknown)
        }
        state.keepsAwake.toggle()
        return .done
    }

    private func media(_ command: MediaCommand) async -> ActionOutcome {
        let current = state.nowPlaying.flatMap { Player(rawValue: $0.playerBundleID) }
        if state.nowPlaying != nil, current == nil, browserCommand?(command) == true { return .done }
        guard let player = ([current].compactMap { $0 } + Player.allCases).first(where: { workspace.isRunning($0.rawValue) }) else { return .failed(.noPlayer) }
        do {
            _ = try await scripts.send(player.event(command), timeout: 30)
            if isStarted, state.nowPlaying == nil { readRunningPlayer() }
            return .done
        } catch let error as ScriptError {
            if error.isDenied { return .needsPermission(player.permission) }
            if error.isTimeout { return .failed(.timedOut) }
            return .failed(error.status == procNotFound ? .noPlayer : .unknown)
        } catch { return .failed(.unknown) }
    }

    /// Corre em segundo plano pelo `Shortcuts Events`. Se essa via estiver vedada, entrega o atalho à app Atalhos.
    private func runShortcut(_ name: String, input: String?) async -> ActionOutcome {
        guard Validation.isShortcutName(name) else { return .failed(.shortcutNotFound) }
        guard (input ?? "").utf8.count <= Validation.maxText else { return .failed(.unknown) }
        guard await launchShortcutsHelper() else { return await openShortcutURL(name, input: input) }
        do {
            let event = ScriptEvent(target: Self.shortcutsHelper, code: "srctrun ", object: .named(name, type: "srct"), input: input)
            _ = try await scripts.send(event, timeout: Self.shortcutDeadline)
            return .done
        } catch let error as ScriptError {
            if error.wasNotDelivered { return await openShortcutURL(name, input: input) }
            if error.isMissingObject { return .failed(.shortcutNotFound) }
            return .failed(error.isTimeout ? .timedOut : .unknown)
        } catch { return .failed(.unknown) }
    }

    private func openShortcutURL(_ name: String, input: String?) async -> ActionOutcome {
        guard let url = Validation.shortcutURL(name: name, input: input), await workspace.open(url) else { return .needsPermission(.automationShortcuts) }
        return .running
    }

    private func launchShortcutsHelper() async -> Bool {
        if workspace.isRunning(Self.shortcutsHelper) { return true }
        guard let url = workspace.appURL(Self.shortcutsHelper) else { return false }
        return await workspace.openApp(at: url, inBackground: true)
    }

    /// Para no primeiro passo que falhar, ou se entretanto houver `stop()` ou a tarefa for cancelada.
    private func runSequence(_ steps: [ActionStep]) async -> ActionOutcome {
        let started = session
        var result = ActionOutcome.done
        for step in steps {
            let outcome = await run(step.action)
            switch outcome {
            case .done: break
            case .running: result = .running
            case .needsPermission, .failed: return outcome
            }
            let delay = step.delayAfter.isFinite ? min(max(step.delayAfter, 0), Validation.maxDelay) : 0
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, session == started else { return .failed(.cancelled) }
        }
        return result
    }
}
#endif
