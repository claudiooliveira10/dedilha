import Foundation
import PainelModel
import Testing
@testable import PainelStore

@MainActor @Suite struct StoreTests {
    private func frame(_ store: DeckStore, _ id: Int) -> GridFrame? { store.tiles(on: uuid(1)).first { $0.id == uuid(id) }?.frame }

    @Test func movingOntoAnotherKeySwapsThem() {
        let store = makeStore(makeDeck([makePage(1)], [makeTile(10, 0, 0), makeTile(11, 3, 2)]))
        store.upsert(makeTile(10, 3, 2))
        #expect(frame(store, 10) == GridFrame(column: 3, row: 2) && frame(store, 11) == GridFrame(column: 0, row: 0))
        store.undo()
        #expect(frame(store, 10) == GridFrame(column: 0, row: 0) && frame(store, 11) == GridFrame(column: 3, row: 2))
    }

    @Test func growingPushesNeighboursOrIsRefusedWhenFull() {
        let store = makeStore(makeDeck([makePage(1, columns: 3, rows: 1)], [makeTile(10, 0, 0), makeTile(11, 1, 0)]))
        store.upsert(makeTile(10, 0, 0, 2, 1))
        #expect(frame(store, 10)?.width == 2 && frame(store, 11)?.column == 2)
        store.upsert(makeTile(10, 0, 0, 3, 1, title: "novo"))
        #expect(frame(store, 10)?.width == 2 && frame(store, 11)?.column == 2)
        #expect(store.tiles(on: uuid(1))[0].content == keyContent("novo"))
    }

    @Test func newKeyNeverDisturbsOthersAndFullPageGrows() {
        let store = makeStore(makeDeck([makePage(1, columns: 2, rows: 1)], [makeTile(10, 0, 0)]))
        store.upsert(makeTile(11, 0, 0))
        #expect(frame(store, 10)?.column == 0 && frame(store, 11)?.column == 1)
        #expect(store.freeFrame(on: uuid(1), width: 1, height: 1) == nil)
        store.upsert(makeTile(12, 0, 0))
        #expect(frame(store, 12)?.row == 1 && store.deck.pages[0].rows == 2)
    }

    @Test func shrinkingThePageKeepsEveryKey() {
        let store = makeStore(makeDeck([makePage(1)], (0..<12).map { makeTile(10 + $0, $0 % 4, $0 / 4) }))
        store.upsert(makePage(1, columns: 2, rows: 1))
        let tiles = store.tiles(on: uuid(1))
        #expect(tiles.count == 12 && !hasOverlap(tiles) && store.deck.pages[0].rows == 6)
        store.undo()
        #expect(store.deck.pages[0].columns == 4 && frame(store, 21) == GridFrame(column: 3, row: 2))
    }

    @Test func pagesCannotNestInsideThemselves() {
        let store = makeStore(makeDeck([makePage(1), makePage(2, parent: 1), makePage(3, parent: 2)]))
        store.upsert(makePage(1, parent: 3))
        store.upsert(makePage(2, parent: 2))
        #expect(store.rootPages().map(\.id) == [uuid(1)])
        #expect(store.childPages(of: uuid(1)).map(\.id) == [uuid(2)])
        store.upsert(makePage(3, parent: 99))
        #expect(store.childPages(of: uuid(2)).map(\.id) == [uuid(3)])
    }

    @Test func deletingAPageTakesItsContentsAndUndoBringsAllBack() {
        var folder = makeTile(12, page: 4, 0, 0)
        folder.content = keyContent("abrir", .openPage(uuid(1)))
        let start = makeDeck([makePage(1), makePage(2, parent: 1), makePage(3, parent: 2), makePage(4)],
                             [makeTile(10, page: 1, 0, 0), makeTile(11, page: 3, 0, 0), folder, makeTile(13, page: 4, 1, 0)])
        let store = makeStore(start), peer = makeStore(start, device: 201)
        store.onLocalChange = peer.apply
        store.deletePage(uuid(1))
        #expect(store.deck.pages.map(\.id) == [uuid(4)] && store.deck.tiles.map(\.id) == [uuid(13)])
        #expect(peer.deck == store.deck)
        store.deletePage(uuid(4))
        #expect(store.deck.pages.count == 1)
        store.undo()
        #expect(store.deck.pages.count == 4 && store.deck.tiles.count == 4 && peer.deck == store.deck)
        store.redo()
        #expect(store.deck.pages.count == 1 && peer.deck == store.deck)
    }

    @Test func undoKeepsWhatTheOtherDeviceChangedSince() {
        let start = makeDeck([makePage(1)], [makeTile(10, 0, 0)])
        let store = makeStore(start), peer = makeStore(start, device: 201)
        peer.onLocalChange = store.apply
        store.onLocalChange = peer.apply
        store.upsert(makeTile(10, 1, 0))
        peer.upsert(makeTile(10, 2, 0))
        #expect(!store.canUndo)
        store.undo()
        #expect(frame(store, 10)?.column == 2)
        #expect(peer.canUndo)
    }

    @Test func typingIsOneUndoStepAndNewEditClearsRedo() {
        let store = makeStore(makeDeck([makePage(1)], [makeTile(10, 0, 0)]))
        store.typingPause = .seconds(60)
        for title in ["a", "ab", "abc"] { store.upsert(makeTile(10, 0, 0, title: title)) }
        store.upsert(makeTile(10, 1, 0, title: "abc"))
        store.undo()
        #expect(store.tiles(on: uuid(1))[0].content == keyContent("abc") && frame(store, 10)?.column == 0)
        store.undo()
        #expect(store.tiles(on: uuid(1))[0].content == keyContent("") && !store.canUndo && store.canRedo)
        store.upsert(makeTile(11, 2, 2))
        #expect(!store.canRedo)
    }

    @Test func undoingTypingKeepsAMoveMadeByTheOtherDeviceMeanwhile() {
        let start = makeDeck([makePage(1)], [makeTile(10, 0, 0)]), store = makeStore(start), peer = makeStore(start, device: 201)
        store.typingPause = .seconds(60)
        store.onLocalChange = peer.apply
        peer.onLocalChange = store.apply
        store.upsert(makeTile(10, 0, 0, title: "a"))
        peer.upsert(makeTile(10, 3, 0, title: "a"))
        store.upsert(makeTile(10, 3, 0, title: "ab"))
        store.undo()
        #expect(frame(store, 10)?.column == 3 && store.deck.tiles[0].content == keyContent("a"))
    }

    @Test func sameContentIsNotAnEdit() {
        let store = makeStore(makeDeck([makePage(1)], [makeTile(10, 0, 0)]))
        store.onLocalChange = { _ in Issue.record("não devia avisar") }
        store.upsert(makeTile(10, 0, 0))
        store.deleteTile(uuid(99))
        #expect(!store.canUndo)
    }

    // MARK: Ficheiro

    @Test func savesAndReopens() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DeckStore(directory: folder, device: uuid(200))
        store.upsert(makePage(1))
        let main = folder.appending(path: "deck.json")
        for _ in 0..<200 where !FileManager.default.fileExists(atPath: main.path) { try await Task.sleep(for: .milliseconds(100)) }
        let saved = try JSONDecoder().decode(Deck.self, from: Data(contentsOf: main))
        #expect(saved == store.deck)
        store.upsert(makeTile(10, 0, 0))
        store.saveNow()
        let reopened = DeckStore(directory: folder, device: uuid(200))
        #expect(reopened.deck == store.deck && reopened.storageIssue == nil)
    }

    @Test func closingTheStoreSavesPendingEdits() {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var store: DeckStore? = DeckStore(directory: folder, device: uuid(200))
        store?.upsert(makePage(1))
        let edited = store?.deck
        store = nil
        #expect(DeckStore(directory: folder, device: uuid(200)).deck == edited)
    }

    @Test func damagedFileComesBackFromBackup() throws {
        let folder = temporaryFolder(), main = folder.appending(path: "deck.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DeckStore(directory: folder, device: uuid(200))
        store.upsert(makePage(1)); store.saveNow()
        let good = store.deck
        store.upsert(makePage(2)); store.saveNow()
        try Data(#"{"schema":1,"pages":[{"#.utf8).write(to: main)
        let recovered = DeckStore(directory: folder, device: uuid(200))
        #expect(recovered.deck.pages == good.pages && recovered.deck.tiles == good.tiles && recovered.storageIssue == .recoveredFromBackup)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "deck-damaged.json").path))
        recovered.saveNow()
        // A edição perdida, que o outro aparelho ainda tem, não ganha às novas, mesmo depois de reabrir.
        let reopened = DeckStore(directory: folder, device: uuid(200))
        var renamed = makePage(2); renamed.name = "nova"
        reopened.upsert(renamed)
        reopened.merge(store.deck)
        #expect(reopened.deck.pages[id: uuid(2)]?.name == "nova")
        #expect(DeckStore(directory: folder, device: uuid(200)).storageIssue == nil)

        try FileManager.default.removeItem(at: main)
        try Data("x".utf8).write(to: folder.appending(path: "deck-backup.json"))
        try Data("x".utf8).write(to: main)
        let fresh = DeckStore(directory: folder, device: uuid(200))
        #expect(fresh.storageIssue == .startedOver && fresh.deck.pages.count == 5)
    }

    @Test func newerFileIsKept() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let newer = Data(#"{"schema":2,"other":true}"#.utf8)
        try newer.write(to: folder.appending(path: "deck.json"))
        let store = DeckStore(directory: folder, device: uuid(200))
        store.saveNow()
        #expect(store.storageIssue == .newerVersion)
        #expect(try Data(contentsOf: folder.appending(path: "deck-newer.json")) == newer)
    }

    @Test func newerFileIsJoinedOnceTheAppCanReadIt() throws {
        let folder = temporaryFolder(), newer = folder.appending(path: "deck-newer.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DeckStore(directory: folder, device: uuid(200))
        store.upsert(makePage(1)); store.saveNow()
        var kept = makePage(2)
        kept.stamp = Stamp(counter: 3, device: uuid(200))
        try JSONEncoder().encode(makeDeck([kept])).write(to: newer)
        let names = DeckStore(directory: folder, device: uuid(200)).deck.pages.map(\.name)
        #expect(names.contains("P1") && names.contains("P2") && !FileManager.default.fileExists(atPath: newer.path))
        #expect(DeckStore(directory: folder, device: uuid(200)).deck.pages.map(\.name) == names)
    }

    // MARK: Cópia antes de juntar

    @Test func copyBeforeJoiningComesBackOnBothDevicesAfterReopening() throws {
        let folder = temporaryFolder(), assets = AssetStore(directory: folder.appending(path: "imagens"))
        defer { try? FileManager.default.removeItem(at: folder) }
        var first: DeckStore? = DeckStore(directory: folder, device: uuid(200), assets: assets)
        let image = try assets.store(imageData: makeImage(width: 9, height: 9, type: .png))
        var page = makePage(1)
        page.icon = .image(assetID: image)
        first?.upsert(page)
        #expect(first?.hasCopyBeforeJoining == false)
        first?.keepCopyBeforeJoining()
        let kept = try #require(first).deck, peer = makeStore(makeDeck([makePage(2)]), device: 201)
        peer.deletePage(uuid(1))
        first?.merge(peer.deck)
        first?.deletePage(uuid(1))
        first = nil

        let store = DeckStore(directory: folder, device: uuid(200), assets: assets)
        #expect(store.hasCopyBeforeJoining && store.deck.pages[id: uuid(1)] == nil && store.missingImages().isEmpty)
        #expect(assets.data(for: .image(assetID: image)) != nil)
        store.onLocalChange = peer.apply
        peer.merge(store.deck)
        store.restoreCopyBeforeJoining()
        #expect(!store.hasCopyBeforeJoining && store.deck.pages.map(\.name) == kept.pages.map(\.name) && peer.deck == store.deck)
        #expect(!DeckStore(directory: folder, device: uuid(200)).hasCopyBeforeJoining)
        store.undo()
        #expect(store.deck.pages[id: uuid(2)] != nil && peer.deck == store.deck)
    }

    // MARK: Página sem Mac

    @Test func existingPanelNeverGainsTheStandalonePage() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var old = StarterDeck.make()
        old.pages.removeAll { $0.id == DeckStore.standalonePageID }
        old.tiles.removeAll { $0.pageID == DeckStore.standalonePageID }
        try JSONEncoder().encode(old).write(to: folder.appending(path: "deck.json"))
        let owner = DeckStore(directory: folder, device: uuid(200)), fresh = makeStore(StarterDeck.make(), device: 201)
        #expect(owner.deck.pages == old.pages && owner.deck.tiles == old.tiles)
        let mine = owner.deck
        owner.merge(fresh.deck); fresh.merge(mine)
        #expect(owner.deck.pages == old.pages && owner.deck.tiles == old.tiles && fresh.deck == owner.deck)
    }

    @Test func failedSaveIsReported() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder)
        let store = DeckStore(directory: folder, device: uuid(200))
        store.saveNow()
        guard case .saveFailed = store.storageIssue else { Issue.record("falha escondida"); return }
    }
}
