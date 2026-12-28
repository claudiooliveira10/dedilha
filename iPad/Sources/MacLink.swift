import Foundation
import Observation
import OSLog
import PainelLink
import PainelModel
import PainelStore

/// Junta a ligação ao painel: sincroniza edições, estado do Mac, catálogo e imagens.
@MainActor @Observable final class MacLink {
    let client: PadClient
    @ObservationIgnored private let panel: PanelSession
    @ObservationIgnored private let assets: AssetStore
    @ObservationIgnored private let preferences: Preferences
    /// Muda quando chega uma imagem, para as vistas que a esperavam se redesenharem.
    private var assetRevision = 0
    /// Imagens já pedidas nesta ligação; o Mac pode não as ter, e pedir outra vez não ajuda.
    @ObservationIgnored private var requested: Set<AssetKey> = []
    /// Guarda-se entre ligações: voltar a ligar não é mudar de app, e a página escolhida fica.
    @ObservationIgnored private var frontApp: String?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    private static let log = Logger(subsystem: "PainelPad", category: "ligacao")

    init(client: PadClient, panel: PanelSession, assets: AssetStore, preferences: Preferences) {
        self.client = client; self.panel = panel; self.assets = assets; self.preferences = preferences
        panel.send = { client.send(.perform(requestID: $0, action: $1)) }
        panel.store.onLocalChange = { [weak panel] change in
            client.send(.change(change))
            panel?.deckChanged()
        }
        panel.catalog.refresh = { client.send(.requestCatalog) }
        let image: (AssetKey) -> Data? = { [weak self] in self?.image($0) }
        panel.data.assets = image
        panel.catalog.image = image
        panel.catalog.storeImage = { [weak self] data in
            defer { self?.assetRevision += 1 }
            return try assets.store(imageData: data)
        }

        // Os Macs emparelhados com uma versão anterior já têm o painel junto.
        if preferences.joinedMacs == nil { preferences.joinedMacs = Set(client.trusted.map(\.id)) }

        let messages = client.messages()
        tasks = [
            Task { [weak self] in for await message in messages { self?.received(message) } },
            Task { [weak self] in
                for await isConnected in Observations({ client.status.isConnected }) where !isConnected { self?.disconnected() }
            },
        ]
        if preferences.usesMac { client.start() }
    }

    /// Começa a procurar Macs; na primeira vez, o sistema pede autorização para a rede local.
    func start() {
        preferences.usesMac = true
        client.start()
    }

    func retry() {
        client.stop()
        start()
    }

    func forget(_ mac: TrustedPeer) {
        client.forget(mac.id)
        preferences.joinedMacs?.remove(mac.id)
        guard client.trusted.isEmpty else { return }
        client.stop()
        preferences.usesMac = false
        panel.catalog.apps = []
        panel.catalog.shortcuts = []
    }

    private func disconnected() {
        panel.data.isConnected = false
        panel.data.mac = nil
    }

    private func received(_ message: LinkMessage) {
        switch message {
        case .welcome(let mac):
            requested = []
            if preferences.joinedMacs?.contains(mac.device) != true {
                panel.store.keepCopyBeforeJoining()
                preferences.joinedMacs?.insert(mac.device)
            }
            panel.data.isConnected = client.status.isConnected
            client.send(.deck(panel.store.deck))
            // Ao editar volta-se a pedir; numa simples religação basta a lista que já cá está.
            if panel.catalog.apps.isEmpty { client.send(.requestCatalog) }
            requestMissingImages()
            // As vistas voltam a pedir as imagens que faltam.
            assetRevision += 1
        case .deck(let deck):
            panel.store.merge(deck)
            panel.deckChanged()
            requestMissingImages()
        case .change(let change):
            panel.store.apply(change)
            panel.deckChanged()
            requestMissingImages()
        case .outcome(let request, let outcome):
            panel.received(outcome, for: request)
        case .macState(let state):
            guard client.status.isConnected else { return }
            panel.data.mac = state
            guard state.frontAppBundleID != frontApp else { return }
            frontApp = state.frontAppBundleID
            if preferences.followsFrontApp, let frontApp { panel.show(pageFor: frontApp) }
        case .catalog(let apps, let shortcuts):
            panel.catalog.apps = apps
            panel.catalog.shortcuts = shortcuts
        case .requestAsset(let key):
            client.send(.asset(key, assets.data(for: key)))
        case .asset(let key, let data):
            guard let data else { return }
            do {
                try assets.save(data, for: key)
                assetRevision += 1
            } catch {
                Self.log.error("Imagem recebida recusada: \(error.localizedDescription, privacy: .public)")
            }
        case .hello, .perform, .requestCatalog, .ping, .pong: break
        }
    }

    /// A imagem, se já cá está; senão pede-a ao Mac. Um ícone de app pede-se uma vez por ligação, porque a app pode tê-lo mudado.
    private func image(_ key: AssetKey) -> Data? {
        _ = assetRevision
        let stored = assets.data(for: key)
        if stored != nil, case .image = key { return stored }
        request(key)
        return stored
    }

    private func request(_ key: AssetKey) {
        if client.status.isConnected, requested.insert(key).inserted { client.send(.requestAsset(key)) }
    }

    /// Todas, e não só as das páginas abertas: assim a cópia de segurança leva-as.
    private func requestMissingImages() {
        for id in panel.store.missingImages() { request(.image(assetID: id)) }
    }
}

extension LinkStatus {
    var isConnected: Bool { if case .connected = self { true } else { false } }
}
