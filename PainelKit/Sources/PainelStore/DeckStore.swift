import Foundation
import Observation
import PainelModel
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// O painel deste aparelho: edição, junção com o outro aparelho, anular/refazer e gravação.
///
/// `deck` guarda os dados tal como foram juntos. Para mostrar, usar `rootPages()`, `childPages(of:)` e `tiles(on:)`,
/// que resolvem sobreposições e ciclos criados por edições simultâneas.
@MainActor @Observable public final class DeckStore {
    public private(set) var deck: Deck
    public let device: DeviceID
    /// Último problema ao abrir ou gravar; pôr a `nil` depois de o mostrar.
    public var storageIssue: DeckStorageIssue?
    /// Cada alteração feita neste aparelho, para enviar ao outro.
    @ObservationIgnored public var onLocalChange: ((DeckChange) -> Void)?

    @ObservationIgnored let assets: AssetStore?
    @ObservationIgnored private let file: DeckFile?
    @ObservationIgnored private var clock: UInt64
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var exitObserver: (any NSObjectProtocol)?

    /// O painel antes de se juntar ao de outro aparelho.
    private var copyBeforeJoining: Deck?

    private var undoSteps: [Step] = []
    private var redoSteps: [Step] = []
    @ObservationIgnored private var lastEdit: ContinuousClock.Instant?
    @ObservationIgnored var typingPause = Duration.seconds(1)
    private static let historyLimit = 100

    /// Carrega o painel de `directory`, ou cria o painel inicial.
    /// Com `assets`, as imagens usadas vão também no ficheiro exportado e as que já ninguém usa são limpas ao abrir.
    public convenience init(directory: URL, device: DeviceID, assets: AssetStore? = nil) {
        let file = DeckFile(directory: directory)
        let loaded = file.load()
        self.init(deck: loaded.deck.map(StarterDeck.retiringStandalonePage) ?? StarterDeck.make(), device: device, file: file, assets: assets)
        storageIssue = loaded.issue
        copyBeforeJoining = file.loadBeforeJoining()
        if let deck = loaded.deck, loaded.issue == nil {
            assets?.removeImages(except: deck.imageIDs.union(copyBeforeJoining?.imageIDs ?? []))
        } else {
            scheduleSave()
        }
        repair()
    }

    init(deck: Deck, device: DeviceID, file: DeckFile?, assets: AssetStore?) {
        self.deck = deck
        self.device = device
        self.file = file
        self.assets = assets
        clock = deck.highestCounter
        #if os(macOS)
        let leaving = NSApplication.willTerminateNotification
        #else
        let leaving = UIApplication.didEnterBackgroundNotification
        #endif
        if file != nil {
            exitObserver = NotificationCenter.default.addObserver(forName: leaving, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.saveNow() }
            }
        }
    }

    isolated deinit {
        exitObserver.map(NotificationCenter.default.removeObserver)
        saveNow()
    }

    /// Painel de demonstração: o painel inicial, só em memória.
    public static func demo() -> DeckStore {
        DeckStore(deck: StarterDeck.make(), device: DeviceID(), file: nil, assets: nil)
    }

    /// Página inicial que funciona toda sem Mac. Só existe nos painéis criados de novo.
    public nonisolated static let standalonePageID = StarterDeck.standalone

    /// Verdadeiro para os títulos das teclas iniciais, em qualquer língua da app: não foram escritos pelo utilizador.
    public nonisolated static func isStarterTitle(_ title: String) -> Bool { StarterDeck.keyTitles.contains(title) }

    // MARK: Ler

    public func rootPages() -> [Page] { deck.children(of: nil) }

    public func childPages(of page: UUID) -> [Page] { deck.children(of: page) }

    /// Teclas e widgets da página, sem sobreposições, por ordem de leitura.
    public func tiles(on page: UUID) -> [Tile] {
        guard let page = deck.pages[id: page] else { return [] }
        return page.laidOut(deck.tiles.filter { $0.pageID == page.id }).tiles
    }

    /// Primeiro lugar livre com este tamanho, ou `nil` se não couber.
    public func freeFrame(on page: UUID, width: Int, height: Int) -> GridFrame? {
        guard width > 0, height > 0 else { return nil }
        let taken = tiles(on: page).map(\.frame)
        guard let page = deck.pages[id: page], width <= page.columns, height <= page.rows else { return nil }
        for row in 0...page.rows - height {
            for column in 0...page.columns - width {
                let frame = GridFrame(column: column, row: row, width: width, height: height)
                if !taken.contains(where: frame.intersects) { return frame }
            }
        }
        return nil
    }

    // MARK: Editar

    /// Uma mãe que não existe ou que criaria um ciclo é ignorada. Se a grelha encolher, as teclas ajustam-se;
    /// as linhas nunca ficam abaixo do que o conteúdo precisa. Uma grelha onde o conteúdo não caiba é recusada.
    public func upsert(_ page: Page) {
        edit { deck in
            let old = deck.pages[id: page.id]
            guard old != nil || deck.pages.count < Limits.pages else { return }
            var page = page.cleaned
            if let old, !page.laidOut(deck.tiles.filter { $0.pageID == page.id }).fits { page.columns = old.columns; page.rows = old.rows }
            if let parent = page.parentID, deck.pages[id: parent] == nil || deck.subtree(of: page.id).contains(parent) {
                page.parentID = deck.effectiveParents[page.id]
            }
            deck.pages[id: page.id] = page
        }
    }

    /// Junta uma página principal no fim e devolve o seu identificador.
    @discardableResult public func addPage(named name: String) -> UUID {
        let order = (rootPages().last?.order ?? 0) + 1
        let page = Page(name: name, icon: .symbol("square.grid.2x2"), order: order, stamp: Stamp(counter: 0, device: device))
        upsert(page)
        return page.id
    }

    /// Põe a tecla no lugar pedido. Se já lá houver outras: ao mover ou aumentar, trocam de lugar ou desviam-se;
    /// uma tecla nova vai para o lugar livre mais próximo. Sem espaço, a mudança de lugar não se faz (nova: a página ganha linhas,
    /// até ao limite; numa página cheia não entra).
    public func upsert(_ tile: Tile) {
        edit { deck in
            guard let page = deck.pages[id: tile.pageID] else { return }
            var tile = tile.cleaned
            tile.frame = page.fitting(tile.frame)
            let others = deck.tiles.filter { $0.pageID == page.id && $0.id != tile.id }
            if let old = deck.tiles[id: tile.id], old.pageID == page.id {
                let hit = others.filter { $0.frame.intersects(tile.frame) }, rest = others.filter { !$0.frame.intersects(tile.frame) }
                if let moved = page.makingRoom(for: tile.frame, from: old.frame, moving: hit, around: rest) {
                    for other in moved { deck.tiles[id: other.id] = other }
                } else {
                    tile.frame = old.frame
                }
            } else {
                guard others.count < Limits.tilesPerPage, page.laidOut(others + [tile]).fits else { return }
            }
            deck.tiles[id: tile.id] = tile
        }
    }

    public func upsert(_ theme: CustomTheme) {
        edit { $0.customThemes[id: theme.id] = theme.cleaned }
    }

    public func setAppearance(_ appearance: Appearance) {
        edit { $0.appearance = appearance.cleaned }
    }

    /// Apaga a página, as que estão dentro dela, o seu conteúdo e as teclas que só serviam para as abrir.
    /// A última página não se apaga.
    public func deletePage(_ id: UUID) {
        edit { deck in
            let doomed = deck.subtree(of: id)
            guard deck.pages.contains(where: { !doomed.contains($0.id) }) else { return }
            deck.pages.removeAll { doomed.contains($0.id) }
            deck.tiles.removeAll { tile in
                if doomed.contains(tile.pageID) { return true }
                if case .key(let key) = tile.content, case .openPage(let target) = key.action { return doomed.contains(target) }
                return false
            }
        }
    }

    public func deleteTile(_ id: UUID) {
        edit { $0.tiles[id: id] = nil }
    }

    /// Onde o tema estava a ser usado volta o tema inicial.
    public func deleteTheme(_ id: UUID) {
        edit { deck in
            deck.customThemes[id: id] = nil
            if deck.appearance.pad.themeID == id.uuidString { deck.appearance.pad.themeID = StarterDeck.themeID }
            if deck.appearance.mac.themeID == id.uuidString { deck.appearance.mac.themeID = StarterDeck.themeID }
        }
    }

    // MARK: Anular e refazer

    public var canUndo: Bool { undoSteps.contains { $0.reversed.applies(to: deck) } }
    public var canRedo: Bool { redoSteps.contains { $0.applies(to: deck) } }

    /// Anula a última edição deste aparelho. O que o outro aparelho alterou entretanto não é desfeito.
    public func undo() {
        lastEdit = nil
        while let step = undoSteps.popLast() {
            if let done = commit(step.reversed.apply) { return redoSteps.append(done.reversed) }
        }
    }

    public func redo() {
        lastEdit = nil
        while let step = redoSteps.popLast() {
            if let done = commit(step.apply) { return undoSteps.append(done) }
        }
    }

    // MARK: Juntar

    public func apply(_ change: DeckChange) {
        let joined = deck.joined(with: change)
        // Dois painéis cheios ainda se juntam; acima disso não é uso real e deixaria a app parada.
        guard joined != deck, joined.isWithinLimits(times: 2) else { return }
        clock = max(clock, joined.highestCounter)
        deck = joined
        scheduleSave()
        repair()
    }

    /// Corrige com uma edição, igual nos dois aparelhos, o que a junção não resolve sozinha.
    private func repair() {
        if deck.needsRepair { commit { _ in } }
    }

    public func merge(_ other: Deck) {
        guard other.schema == Deck.currentSchema else { return }
        apply(DeckChange(other))
    }

    public var hasCopyBeforeJoining: Bool { copyBeforeJoining != nil }

    /// Guarda o painel tal como está. Chamar antes da primeira junção com um aparelho novo; substitui a cópia anterior.
    public func keepCopyBeforeJoining() {
        copyBeforeJoining = deck
        do { try file?.saveBeforeJoining(deck) } catch { saved(error) }
    }

    /// Repõe o painel guardado, nos dois aparelhos, numa só edição que se pode anular.
    public func restoreCopyBeforeJoining() {
        guard let copy = copyBeforeJoining else { return }
        replace(with: copy)
        copyBeforeJoining = nil
        saveNow()
        if case .saveFailed = storageIssue { return }
        file?.removeBeforeJoining()
    }

    // MARK: Gravar

    /// Grava já, sem esperar. Chamado também ao sair da app.
    public func saveNow() {
        guard let file else { return }
        let pending = saveTask != nil
        saveTask?.cancel()
        saveTask = nil
        do { try file.saveAndWait(pending ? deck : nil) } catch { saved(error) }
    }

    private func scheduleSave() {
        guard let file, saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            saveTask = nil
            file.save(deck) { [weak self] error in Task { @MainActor in self?.saved(error) } }
        }
    }

    private func saved(_ error: (any Error)?) {
        if let error {
            storageIssue = .saveFailed(error.localizedDescription)
        } else if case .saveFailed = storageIssue {
            storageIssue = nil
        }
    }

    // MARK: Interno

    func replace(with new: Deck) {
        edit { deck in
            deck.pages = new.pages
            deck.tiles = new.tiles
            deck.customThemes = new.customThemes
            deck.appearance = new.appearance
        }
    }

    func edit(_ body: (inout Deck) -> Void) {
        guard let step = commit(body) else { return }
        let now = ContinuousClock.now
        if let lastEdit, now - lastEdit < typingPause, let merged = undoSteps.last?.absorbing(step) {
            undoSteps[undoSteps.count - 1] = merged
        } else {
            undoSteps.append(step)
            if undoSteps.count > Self.historyLimit { undoSteps.removeFirst() }
        }
        lastEdit = now
        redoSteps = []
    }

    /// Aplica a edição ao painel tal como se vê, dá `stamp` novo só ao que mudou, grava e avisa.
    @discardableResult private func commit(_ body: (inout Deck) -> Void) -> Step? {
        // Apagar leva um `stamp` abaixo do das alterações, para um id reaproveitado (importação) não se apagar a si próprio.
        let deletion = Stamp(counter: min(clock + 1, Stamp.maxCounter - 1), device: device)
        let stamp = Stamp(counter: deletion.counter + 1, device: device)
        var draft = deck.laidOut
        body(&draft)
        draft.recoverOrphans()
        if draft.pages.isEmpty { draft.pages = [StarterDeck.blankPage] }
        draft.restamp(changesFrom: deck, with: stamp)
        draft = draft.laidOut
        draft.restamp(changesFrom: deck, with: stamp)

        let step = Step(from: deck, to: draft)
        var change = DeckChange()
        change.pages = draft.pages.filter { $0.stamp == stamp }
        change.tiles = draft.tiles.filter { $0.lastStamp == stamp }
        change.customThemes = draft.customThemes.filter { $0.stamp == stamp }
        change.appearance = draft.appearance.stamp == stamp ? draft.appearance : nil
        let removed = step.pages.filter { $0.after == nil }.map(\.id) + step.tiles.filter { $0.after == nil }.map(\.id)
            + step.themes.filter { $0.after == nil }.map(\.id)
        change.tombstones = Dictionary(removed.map { ($0, deletion) }, uniquingKeysWith: { $1 })
        guard !change.isEmpty else { return nil }

        clock = stamp.counter
        deck = deck.joined(with: change)
        scheduleSave()
        onLocalChange?(change)
        return step.isEmpty ? nil : step
    }
}

private extension Deck {
    mutating func restamp(changesFrom old: Deck, with stamp: Stamp) {
        pages.restamp(changesFrom: old.pages, deletions: old.tombstones, with: stamp)
        tiles.restamp(changesFrom: old.tiles, deletions: old.tombstones, with: stamp)
        customThemes.restamp(changesFrom: old.customThemes, deletions: old.tombstones, with: stamp)
        appearance.restamp(changesFrom: old.appearance, deletion: nil, with: stamp)
    }
}

private extension Array where Element: Entity {
    mutating func restamp(changesFrom old: [Element], deletions: [UUID: Stamp], with stamp: Stamp) {
        let old = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        for index in indices {
            let id = self[index].id
            self[index].restamp(changesFrom: old[id], deletion: deletions[id], with: stamp)
        }
    }
}
