import Foundation
import Observation
import PainelEditor
import PainelModel
import PainelStore
import PainelWidgets

/// Um painel aberto: o do utilizador ou o de demonstração. Só difere quem recebe as ações.
@MainActor @Observable final class PanelSession {
    let store: DeckStore
    let data: WidgetData
    let catalog: MacCatalog
    var page: UUID { didSet { if page != oldValue { pageChanged(page) } } }
    var isEditing = false
    var selection: UUID?
    private(set) var outcomes: [UUID: ActionOutcome] = [:]

    @ObservationIgnored var send: (_ request: UUID, _ action: DeckAction) -> Void = { _, _ in }
    @ObservationIgnored var pageChanged: (UUID) -> Void = { _ in }
    /// Último pedido de cada tecla; as respostas a pedidos anteriores já não interessam.
    @ObservationIgnored private var requests: [UUID: UUID] = [:]

    /// Os widgets não dizem de que peça vem a ação. Com um id que não é de nenhuma tecla, o painel mostra só o aviso.
    private static let widgets = UUID()
    /// O Mac diz `running` ao fim de um segundo; muito mais do que isto sem nada é falta de resposta.
    private static let patience = Duration.seconds(20)

    init(store: DeckStore, data: WidgetData, catalog: MacCatalog, page: UUID? = nil) {
        self.store = store; self.data = data; self.catalog = catalog
        let known = store.deck.pages.map(\.id)
        self.page = page.flatMap { known.contains($0) ? $0 : nil } ?? store.rootPages().first?.id ?? UUID()
        data.perform = { [weak self] in self?.perform(Self.widgets, $0) }
        deckChanged()
    }

    /// Sem ligação nada se envia; o painel já o disse na própria tecla.
    func perform(_ tile: UUID, _ action: DeckAction) {
        outcomes[tile] = nil
        requests[tile] = nil
        guard data.isConnected else { return }
        let request = UUID()
        requests[tile] = request
        send(request, action)
        Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            guard let self, requests[tile] == request, outcomes[tile] == nil else { return }
            outcomes[tile] = .failed(.timedOut)
        }
    }

    func received(_ outcome: ActionOutcome, for request: UUID) {
        guard let tile = requests.first(where: { $0.value == request })?.key else { return }
        outcomes[tile] = outcome
        if outcome != .running { requests[tile] = nil }
    }

    /// Temporizadores de widgets apagados não devem tocar.
    func deckChanged() { data.keepTimers(Set(store.deck.tiles.map(\.id))) }

    /// Mostra a página pedida para a app que ficou ativa no Mac.
    func show(pageFor bundleID: String) {
        guard !isEditing, let match = store.deck.pages.first(where: { $0.autoShowBundleIDs.contains(bundleID) }) else { return }
        page = match.id
    }
}
