import AppKit
import Observation
import PainelEditor
import PainelLink
import PainelMacActions
import PainelModel
import PainelStore
import PainelWidgets
import SwiftUI
import SystemConfiguration

/// Junta o painel, a ligação ao iPad e as ações no Mac.
@MainActor @Observable final class AppModel {
    let store: DeckStore
    let host: MacHost
    let mac = MacController()
    let widgets = WidgetData()
    let catalog = MacCatalog()
    let aiUsage = AIUsageSource()
    let macName: String
    /// O painel da janela e o da barra de menus têm cada um a sua página.
    let window: PanelSession
    let quick: PanelSession

    /// Falha de uma ação pedida por um widget, que não tem onde a mostrar.
    private(set) var widgetProblem: String?
    /// Aceitar iPads. Começa desligado, para só pedir acesso à rede local quando for preciso.
    private(set) var acceptsPads: Bool
    /// Aceitar o que a extensão do navegador diz que está a tocar.
    private(set) var showsBrowser: Bool
    let isFirstLaunch: Bool

    @ObservationIgnored var openWindow: OpenWindowAction? { didSet { pendingWindow.map(show) } }
    @ObservationIgnored private var pendingWindow: WindowID?
    @ObservationIgnored private var openWindows: Set<WindowID> = []
    @ObservationIgnored private let assets: AssetStore
    @ObservationIgnored private let browser = BrowserBridge()
    @ObservationIgnored private var aiPolling: [Task<Void, Never>] = []
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var problemExpiry: Task<Void, Never>?
    @ObservationIgnored private var linkActivity: (any NSObjectProtocol)?
    /// O que os iPads mandaram fazer e ainda não acabou.
    @ObservationIgnored private var requests: [UUID: Task<Void, Never>] = [:]
    /// Permitiu-se um iPad novo, que ainda não se ligou.
    @ObservationIgnored private var isJoining = false
    /// Ícones já desenhados para os painéis deste Mac.
    @ObservationIgnored private var appIcons: [String: Data] = [:]
    /// Imagens pedidas ao iPad nesta ligação e ainda por chegar.
    @ObservationIgnored private var requestedImages: Set<AssetKey> = []
    /// Muda quando chega uma imagem, para quem a mostra se redesenhar.
    private var imagesVersion = 0

    private enum Key { static let acceptsPads = "acceptsPads", welcomed = "welcomed", device = "localDevice", allowedSchemes = "allowedSchemes", showsBrowser = "showsBrowser" }

    init() {
        let folder = URL.applicationSupportDirectory.appending(path: "Painel")
        macName = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac"
        let identity = DeviceIdentityStore(service: Bundle.main.bundleIdentifier ?? "painel")
        assets = AssetStore(directory: folder.appending(path: "Images"))
        store = DeckStore(directory: folder, device: (try? identity.info(name: macName).device) ?? Self.localDevice(), assets: assets)
        host = MacHost(identity: identity, name: macName)
        let page = store.rootPages().first?.id ?? UUID()
        window = PanelSession(page: page)
        quick = PanelSession(page: page)
        acceptsPads = defaults.bool(forKey: Key.acceptsPads)
        showsBrowser = defaults.bool(forKey: Key.showsBrowser)
        isFirstLaunch = !defaults.bool(forKey: Key.welcomed)
    }

    /// Sem porta-chaves não há identidade para a ligação, mas o painel do Mac continua a funcionar.
    private static func localDevice() -> DeviceID {
        if let saved = UserDefaults.standard.string(forKey: Key.device).flatMap(UUID.init) { return saved }
        let new = UUID()
        UserDefaults.standard.set(new.uuidString, forKey: Key.device)
        return new
    }

    // MARK: Início e fim

    func start() {
        connectModules()
        updateSampling()
        mac.start()
        tasks.append(Task { [weak self, messages = host.messages()] in
            for await message in messages { self?.receive(message) }
        })
        follow { [mac] in mac.state } then: { [weak self] state in
            self?.widgets.mac = state
            self?.host.send(.macState(state))
        }
        follow { [mac] in mac.state.frontAppBundleID } then: { [weak self] in self?.showPage(forApp: $0) }
        follow { [host] in host.status.isConnected } then: { [weak self] in
            self?.keepResponsive($0)
            self?.updateSampling()
        }
        tasks.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: NSWindow.didChangeOcclusionStateNotification).map({ _ in () }) { self?.updateSampling() }
        })
        follow { [mac] in mac.allowedSchemes } then: { [defaults] in defaults.set($0.sorted(), forKey: Key.allowedSchemes) }
        follow { [store] in Set(store.deck.tiles.map(\.id)) } then: { [weak self] in self?.widgets.keepTimers($0) }
        follow { [store] in store.deck.tiles.contains { if case .widget(let widget) = $0.content { widget.kind == .aiUsage } else { false } } } then: { [weak self] in self?.pollAIUsage($0) }
        if acceptsPads { host.start() }
        if showsBrowser { browser.start() }
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        aiPolling.forEach { $0.cancel() }
        browser.stop()
        host.stop()
        mac.stop()
    }

    private func connectModules() {
        store.onLocalChange = { [weak self] in self?.host.send(.change($0)) }
        mac.confirmURL = { await Dialog.confirmAddress($0) }
        mac.allowedSchemes = Set(defaults.stringArray(forKey: Key.allowedSchemes) ?? [])
        mac.browserCommand = { [browser] in browser.send($0) }
        browser.onTrack = { [mac] in mac.setBrowserTrack($0) }
        widgets.isConnected = true
        widgets.assets = { [weak self] in self?.image($0) }
        widgets.perform = { [weak self] action in Task { await self?.performForWidget(action) } }
        catalog.image = { [weak self] in self?.image($0) }
        catalog.storeImage = { [assets] in try assets.store(imageData: $0) }
        catalog.refresh = { [weak self] in Task { await self?.loadCatalog() } }
        catalog.requestShortcutsAccess = { [weak self] in Task { await self?.requestPermission(.automationShortcuts) } }
    }

    /// Chama `action` com o valor atual e a cada mudança.
    private func follow<Value: Equatable & Sendable>(_ value: @escaping @MainActor @Sendable () -> Value, then action: @escaping @MainActor (Value) -> Void) {
        tasks.append(Task {
            var last: Value?
            for await new in changes(of: value) where new != last {
                last = new
                action(new)
            }
        })
    }

    // MARK: Janelas

    func show(_ id: WindowID) {
        guard let openWindow else { return pendingWindow = id }
        pendingWindow = nil
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        openWindow(id: id.rawValue)
    }

    func windowOpened(_ id: WindowID) {
        openWindows.insert(id)
        NSApp.setActivationPolicy(.regular)
    }

    func windowClosed(_ id: WindowID) {
        openWindows.remove(id)
        if id == .main { window.isEditing = false }
        if openWindows.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }

    func finishWelcome() { defaults.set(true, forKey: Key.welcomed) }

    func edit(page: UUID) {
        window.page = page
        window.isEditing = true
        show(.main)
    }

    func addPage() {
        edit(page: store.addPage(named: String(localized: "New Page")))
    }

    /// Página escolhida para a app que ficou à frente; não interrompe uma edição.
    private func showPage(forApp bundleID: String?) {
        guard let bundleID, let page = store.deck.pages.first(where: { $0.autoShowBundleIDs.contains(bundleID) }) else { return }
        for session in [window, quick] where !session.isEditing { session.page = page.id }
    }

    // MARK: Ligação

    var isPadConnected: Bool { host.status.isConnected }

    func setAcceptsPads(_ on: Bool) {
        acceptsPads = on
        defaults.set(on, forKey: Key.acceptsPads)
        if on { host.start() } else {
            host.stop()
            cancelRequests()
        }
    }

    func beginPairing(_ method: PairingMethod) {
        isJoining = false
        setAcceptsPads(true)
        host.beginPairing(method: method)
    }

    func approvePairing() {
        isJoining = true
        host.approve()
    }

    func forget(_ pad: DeviceID) {
        host.forget(pad)
        cancelRequests()
    }

    /// Não se sabe de que iPad veio cada pedido: param todos.
    private func cancelRequests() { requests.values.forEach { $0.cancel() } }

    private func receive(_ message: LinkMessage) {
        switch message {
        case .hello:
            if isJoining {
                isJoining = false
                store.keepCopyBeforeJoining()
            }
            requestedImages = []
            requestMissingImages()
            host.send(.deck(store.deck))
            host.send(.macState(mac.state))
        case .deck(let deck):
            let before = store.deck
            store.merge(deck)
            // Outros iPads ligados também precisam do que este trouxe. Sem novidade não se responde, e a troca acaba.
            if store.deck != before { host.send(.deck(store.deck)) }
            requestMissingImages()
        case .change(let change):
            store.apply(change)
            requestMissingImages()
        case .perform(let id, let action):
            requests[id] = Task {
                let outcome = await mac.perform(action) { [host] in host.send(.outcome(requestID: id, .running)) }
                requests[id] = nil
                host.send(.outcome(requestID: id, outcome))
            }
        case .requestCatalog:
            Task { await loadCatalog() }
        case .requestAsset(.appIcon(let bundleID)):
            Task(priority: .utility) { host.send(.asset(.appIcon(bundleID: bundleID), await currentIcon(bundleID))) }
        case .requestAsset(let key):
            host.send(.asset(key, assets.data(for: key)))
        case .asset(let key, let data):
            // Só entra o que se pediu.
            guard let data, requestedImages.contains(key), (try? assets.save(data, for: key)) != nil else { return }
            requestedImages.remove(key)
            imagesVersion += 1
            // Outro iPad pode tê-la pedido antes de ela cá chegar.
            if host.hasSeveralPads { host.send(.asset(key, data)) }
        case .welcome, .outcome, .macState, .catalog, .ping, .pong:
            break
        }
    }

    private func loadCatalog() async {
        let found = await mac.catalog()
        catalog.apps = found.apps
        catalog.shortcuts = found.shortcuts
        host.send(.catalog(apps: found.apps, shortcuts: found.shortcuts))
    }

    /// Com um iPad ligado, o macOS não deve abrandar a app por estar sem janelas. O Mac pode adormecer na mesma.
    private func keepResponsive(_ on: Bool) {
        if on, linkActivity == nil {
            linkActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "iPad connected")
        } else if !on, let activity = linkActivity {
            ProcessInfo.processInfo.endActivity(activity)
            linkActivity = nil
        }
    }

    /// Os números do sistema e a posição da faixa só se leem quando alguém os pode ver.
    private func updateSampling() {
        mac.isSampling = isPadConnected || NSApp.windows.contains { $0.canBecomeKey && $0.occlusionState.contains(.visible) }
    }

    // MARK: Imagens

    /// Desenha o ícone de novo, porque a app pode tê-lo mudado, e corrige o que os painéis deste Mac mostram.
    private func currentIcon(_ bundleID: String) async -> Data? {
        let icon = await mac.renderIcon(bundleID: bundleID, size: 256)
        if let icon, let known = appIcons[bundleID], known != icon {
            appIcons[bundleID] = icon
            imagesVersion += 1
        }
        return icon
    }

    private func image(_ key: AssetKey) -> Data? {
        _ = imagesVersion
        guard case .appIcon(let bundleID) = key else { return assets.data(for: key) }
        if let known = appIcons[bundleID] { return known }
        let icon = mac.icon(bundleID: bundleID, size: 256)
        appIcons[bundleID] = icon
        return icon
    }

    /// Pede ao iPad, uma vez por ligação, as imagens do painel que este Mac não tem, mesmo sem nada à vista:
    /// a cópia que se exporta e os outros iPads também precisam delas.
    private func requestMissingImages() {
        guard isPadConnected else { return }
        for id in store.missingImages() where requestedImages.insert(.image(assetID: id)).inserted {
            host.send(.requestAsset(.image(assetID: id)))
        }
    }

    // MARK: Navegador e uso de IA

    func setShowsBrowser(_ on: Bool) {
        showsBrowser = on
        defaults.set(on, forKey: Key.showsBrowser)
        if on { browser.start() } else { browser.stop() }
    }

    func refreshAIUsage() async { mac.setAIUsage(await aiUsage.read()) }

    func askAIUsage() async {
        await aiUsage.ask()
        await refreshAIUsage()
    }

    func setAIUsageMinutes(_ minutes: Int) {
        aiUsage.setMinutes(minutes)
        // Recomeça a contar com o intervalo novo.
        if aiPolling.isEmpty { Task { await askAIUsage() } } else { pollAIUsage(true) }
    }

    /// Só se leem as pastas enquanto houver um widget que mostre os limites.
    private func pollAIUsage(_ on: Bool) {
        aiPolling.forEach { $0.cancel() }
        guard on else { aiPolling = []; return }
        aiPolling = [
            Task { [weak self] in
                while !Task.isCancelled {
                    await self?.refreshAIUsage()
                    try? await Task.sleep(for: .seconds(3))
                }
            },
            Task { [weak self] in
                while !Task.isCancelled, let minutes = self?.aiUsage.minutes, minutes > 0 {
                    await self?.askAIUsage()
                    try? await Task.sleep(for: .seconds(minutes * 60))
                }
            },
        ]
    }

    // MARK: Ações

    private func performForWidget(_ action: DeckAction) async {
        let outcome = await mac.perform(action)
        problemExpiry?.cancel()
        widgetProblem = outcome.widgetProblem
        guard widgetProblem != nil else { return }
        problemExpiry = Task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { widgetProblem = nil }
        }
    }

    @discardableResult func requestPermission(_ kind: PermissionKind) async -> PermissionStatus {
        let status = await mac.requestPermission(kind)
        if kind == .automationShortcuts, status == .granted { await loadCatalog() }
        return status
    }

    // MARK: Tema deste Mac

    var themeSelection: ThemeSelection {
        get { store.deck.appearance.linked ? store.deck.appearance.pad : store.deck.appearance.mac }
        set {
            var appearance = store.deck.appearance
            if appearance.linked { appearance.pad = newValue }
            appearance.mac = newValue
            store.setAppearance(appearance)
        }
    }
}

/// Um painel no ecrã: a página, a edição e o resultado de cada tecla.
@MainActor @Observable final class PanelSession {
    var page: UUID
    var isEditing = false
    var selection: UUID?
    private(set) var outcomes: [UUID: ActionOutcome] = [:]
    @ObservationIgnored private var latest: [UUID: UUID] = [:]

    init(page: UUID) { self.page = page }

    func perform(_ tile: Tile, _ action: DeckAction, on mac: MacController) {
        let run = UUID()
        latest[tile.id] = run
        outcomes[tile.id] = nil
        Task {
            // O painel tem de ver o resultado anterior desaparecer; senão, um igual não conta como novo.
            async let cleared: Void? = try? Task.sleep(for: .milliseconds(50))
            let outcome = await mac.perform(action) { self.report(.running, tile.id, run) }
            await cleared
            report(outcome, tile.id, run)
        }
    }

    /// Só conta o último toque em cada tecla.
    private func report(_ outcome: ActionOutcome, _ tile: UUID, _ run: UUID) {
        if latest[tile] == run { outcomes[tile] = outcome }
    }
}

extension LinkStatus {
    var isConnected: Bool { if case .connected = self { true } else { false } }
}

private extension ActionOutcome {
    var widgetProblem: String? {
        switch self {
        case .done, .running: nil
        case .needsPermission: String(localized: "This needs your permission. Open Settings › Permissions to allow it.")
        case .failed(.noPlayer): String(localized: "Nothing is playing. Open Music or Spotify and try again.")
        case .failed(.unsupportedDevice): String(localized: "The current sound device doesn’t allow this. Choose another in Sound settings.")
        case .failed: String(localized: "The Mac couldn’t finish this action. Try again.")
        }
    }
}
