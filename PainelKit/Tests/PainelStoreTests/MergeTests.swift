import Foundation
import PainelModel
import Testing
@testable import PainelStore

@MainActor @Suite struct MergeTests {
    /// Alterações ao acaso sobre poucos ids, com muitos empates de `stamp` e valores fora dos limites.
    nonisolated static func randomChange(_ g: inout SeededGenerator) -> DeckChange {
        var change = DeckChange()
        func stamp(_ g: inout SeededGenerator) -> Stamp {
            Stamp(counter: Int.random(in: 0..<30, using: &g) == 0 ? .max : .random(in: 1...6, using: &g), device: uuid(.random(in: 200...202, using: &g)))
        }
        for _ in 0..<Int.random(in: 0...3, using: &g) {
            var page = makePage(.random(in: 1...4, using: &g), parent: Bool.random(using: &g) ? .random(in: 1...4, using: &g) : nil,
                                columns: .random(in: -1...14, using: &g), rows: .random(in: 0...4, using: &g))
            page.order = .random(in: 0...2, using: &g)
            page.stamp = stamp(&g)
            change.pages.append(page)
        }
        for _ in 0..<Int.random(in: 0...6, using: &g) {
            var tile = makeTile(.random(in: 10...20, using: &g), page: .random(in: 1...4, using: &g), .random(in: -2...20, using: &g), .random(in: 0...4, using: &g),
                                .random(in: 0...3, using: &g), .random(in: 1...2, using: &g), title: "\(Int.random(in: 0...3, using: &g))")
            tile.stamp = stamp(&g)
            // Só o conteúdo ou só o lugar posterior a apagar corrige-se com uma edição (ver `needsRepair`), não na junção.
            tile.placeStamp = tile.id < uuid(15) ? stamp(&g) : tile.stamp
            change.tiles.append(tile)
        }
        if Bool.random(using: &g) {
            let theme = ThemeSelection(themeID: "t\(Int.random(in: 0...3, using: &g))")
            change.appearance = Appearance(linked: .random(using: &g), pad: theme, mac: theme, stamp: stamp(&g))
        }
        for _ in 0..<Int.random(in: 0...3, using: &g) {
            let id = Bool.random(using: &g) ? Int.random(in: 1...4, using: &g) : .random(in: 15...20, using: &g)
            change.tombstones[uuid(id)] = stamp(&g)
        }
        return change
    }

    @Test func orderGroupingAndRepetitionDoNotMatter() {
        for seed in 0..<400 {
            var g = SeededGenerator(UInt64(seed))
            let base = makeDeck([makePage(1)])
            let changes = (0..<6).map { _ in Self.randomChange(&g) }
            let expected = changes.reduce(base) { $0.joined(with: $1) }

            let shuffled = (changes + changes.shuffled(using: &g).prefix(3)).shuffled(using: &g)
            #expect(shuffled.reduce(base) { $0.joined(with: $1) } == expected, "ordem, seed \(seed)")

            let split = Int.random(in: 0...6, using: &g)
            let left = changes[..<split].reduce(base) { $0.joined(with: $1) }, right = changes[split...].reduce(base) { $0.joined(with: $1) }
            #expect(left.joined(with: DeckChange(right)) == expected, "associativa, seed \(seed)")
            #expect(right.joined(with: DeckChange(left)) == expected, "comutativa, seed \(seed)")
            #expect(expected.joined(with: DeckChange(expected)) == expected, "idempotente, seed \(seed)")
        }
    }

    @Test func anyMergedDeckIsShownWithoutOverlapsAndWithEveryPageReachable() {
        for seed in 0..<300 {
            var g = SeededGenerator(UInt64(seed) + 5_000)
            let deck = (0..<8).map { _ in Self.randomChange(&g) }.reduce(makeDeck([makePage(1)])) { $0.joined(with: $1) }
            let shown = deck.laidOut
            for page in shown.pages {
                let tiles = shown.tiles.filter { $0.pageID == page.id }
                #expect(!hasOverlap(tiles))
                #expect(tiles.allSatisfy { page.contains($0.frame) })
            }
            #expect(shown.laidOut == shown)
            let reachable = deck.children(of: nil).reduce(into: Set<UUID>()) { $0.formUnion(deck.subtree(of: $1.id)) }
            #expect(reachable == Set(deck.pages.map(\.id)), "seed \(seed)")
        }
    }

    @Test func deletionWinsOverOlderEditsAndLosesToNewer() {
        let base = makeDeck([makePage(1)], [makeTile(10, 0, 0)])
        var deletion = DeckChange()
        deletion.tombstones = [uuid(10): Stamp(counter: 5, device: uuid(200))]
        var old = DeckChange(), new = DeckChange()
        old.tiles = [makeTile(10, 1, 1)]
        old.tiles[0].stamp = Stamp(counter: 5, device: uuid(199)); old.tiles[0].placeStamp = old.tiles[0].stamp
        new.tiles = [makeTile(10, 2, 2)]
        new.tiles[0].stamp = Stamp(counter: 6, device: uuid(199)); new.tiles[0].placeStamp = new.tiles[0].stamp
        #expect(base.joined(with: deletion).joined(with: old).tiles.isEmpty)
        #expect(base.joined(with: new).joined(with: deletion).tiles.map(\.frame.column) == [2])
    }

    /// Dois aparelhos a editar sem ligação e a trocar tudo, em qualquer ordem, acabam iguais e sem mais mensagens.
    @Test func twoStoresConverge() throws {
        for seed in 0..<60 {
            var g = SeededGenerator(UInt64(seed) + 900)
            let start = makeDeck([makePage(1), makePage(2)], (0..<10).map { makeTile(10 + $0, $0 % 4, $0 / 4) })
            // Metade das vezes, o que se troca passa pelo formato antigo, sem `placeStamp`.
            let isOld = seed.isMultiple(of: 2)
            let stores = [makeStore(isOld ? try inOldFormat(start) : start, device: 200), makeStore(start, device: 201)]
            var inbox: [[DeckChange]] = [[], []]
            stores[0].onLocalChange = { inbox[1].append($0) }
            stores[1].onLocalChange = { inbox[0].append($0) }
            for round in 0..<5 {
                for store in stores {
                    for _ in 0..<4 {
                        switch Int.random(in: 0..<9, using: &g) {
                        case 7, 8:
                            // Só o texto, no lugar onde estiver.
                            guard var tile = store.deck.tiles.randomElement(using: &g) else { break }
                            tile.content = keyContent("texto \(round)")
                            store.upsert(tile)
                        case 0: store.deleteTile(uuid(.random(in: 10...24, using: &g)))
                        case 1: store.undo()
                        case 2: store.redo()
                        case 3: store.deletePage(uuid(.random(in: 1...3, using: &g)))
                        case 4: store.upsert(makePage(.random(in: 1...3, using: &g), parent: .random(in: 1...3, using: &g), columns: .random(in: 2...5, using: &g), rows: .random(in: 1...3, using: &g)))
                        default:
                            store.upsert(makeTile(.random(in: 10...24, using: &g), page: .random(in: 1...3, using: &g), .random(in: 0...4, using: &g), .random(in: 0...3, using: &g),
                                                  .random(in: 1...2, using: &g), .random(in: 1...2, using: &g), title: "\(round)"))
                        }
                        #expect(!store.deck.pages.isEmpty)
                    }
                }
                var rounds = 0
                while inbox.contains(where: { !$0.isEmpty }) {
                    let delivery = inbox
                    inbox = [[], []]
                    for change in delivery[0].shuffled(using: &g) { stores[0].apply(change) }
                    for change in delivery[1].shuffled(using: &g) { stores[1].apply(change) }
                    rounds += 1
                    if rounds > 20 { Issue.record("não estabiliza, seed \(seed)"); return }
                }
                #expect(stores[0].deck == stores[1].deck, "seed \(seed)")
                let pages = Set(stores[0].deck.pages.map(\.id))
                #expect(stores[0].deck.tiles.allSatisfy { pages.contains($0.pageID) }, "teclas escondidas, seed \(seed)")
            }
        }
    }

    @Test func hugeCounterFromPeerIsRefusedAndEditingStillWorks() {
        let store = makeStore(makeDeck([makePage(1)]))
        var change = DeckChange()
        change.pages = [makePage(1)]
        change.pages[0].stamp = Stamp(counter: .max, device: uuid(201))
        change.tombstones = [uuid(1): Stamp(counter: .max, device: uuid(201))]
        store.apply(change)
        store.upsert(makeTile(10, 0, 0))
        #expect(store.deck.pages.count == 1 && store.deck.tiles.count == 1)
    }

    @Test func hostileValuesFromPeerAreContained() {
        let store = makeStore(makeDeck([makePage(1)]))
        var change = DeckChange()
        var page = makePage(1, columns: .max, rows: .min)
        page.name = String(repeating: "\u{301}", count: 100_000)
        page.icon = .image(assetID: "../../x")
        var tile = makeTile(10, .max, .min, .max, .min)
        tile.content = keyContent("k", .sequence([ActionStep(action: .volume(.set(9)), delayAfter: 1e300)]))
        page.stamp = Stamp(counter: 1, device: uuid(201)); tile.stamp = page.stamp
        change.pages = [page, page]; change.tiles = [tile]
        store.apply(change)
        let received = store.deck.pages[0]
        #expect(received.columns == 12 && received.rows == 1 && received.name.utf8.count <= 200 && received.icon == .symbol("photo"))
        guard case .key(let key) = store.tiles(on: page.id)[0].content, case .sequence(let steps) = key.action else { Issue.record(); return }
        #expect(steps[0].action == .volume(.set(1)) && steps[0].delayAfter == 60)
    }

    // MARK: Lugar e conteúdo

    private func pair(_ deck: Deck) -> (DeckStore, DeckStore) { (makeStore(deck, device: 200), makeStore(deck, device: 201)) }

    private func exchange(_ a: DeckStore, _ b: DeckStore) {
        for _ in 0..<5 { let deck = a.deck; a.merge(b.deck); b.merge(deck) }
        #expect(a.deck == b.deck)
    }

    @Test func textAndMoveMadeApartBothStay() throws {
        for writerIsBusier in [true, false] {
            let (pad, mac) = pair(try inOldFormat(makeDeck([makePage(1)], [makeTile(10, 0, 0), makeTile(11, 3, 2)])))
            if writerIsBusier { for n in 0..<5 { pad.upsert(makeTile(12, 1, 1, title: "\(n)")) } }
            pad.upsert(makeTile(10, 0, 0, title: "texto longo"))
            mac.upsert(makeTile(11, 0, 0))
            exchange(pad, mac)
            let note = try #require(pad.tiles(on: uuid(1)).first { $0.id == uuid(10) })
            #expect(note.content == keyContent("texto longo") && note.frame == GridFrame(column: 3, row: 2))
        }
    }

    @Test func oldFormatReadsThePlaceStampFromTheOnlyStamp() throws {
        var tile = makeTile(10, 2, 1, title: "k")
        tile.stamp = Stamp(counter: 7, device: uuid(200))
        tile.placeStamp = Stamp(counter: 9, device: uuid(201))
        #expect(try JSONDecoder().decode(Tile.self, from: JSONEncoder().encode(tile)) == tile)
        let old = try inOldFormat(makeDeck([makePage(1)], [tile])).tiles[0]
        #expect(old.placeStamp == tile.stamp && old.hasSameContent(as: tile))
    }

    // MARK: Teclas sem página

    @Test func keysChangedOnAPageTheOtherDeletedAreRecovered() {
        let (pad, mac) = pair(StarterDeck.make())
        let work = mac.rootPages()[2].id
        mac.deletePage(work)
        for var tile in pad.tiles(on: work).prefix(10) { tile.content = keyContent("minha"); pad.upsert(tile) }
        exchange(pad, mac)
        let recovered = mac.tiles(on: StarterDeck.recoveredPage.id)
        #expect(recovered.count == 10 && recovered.allSatisfy { $0.content == keyContent("minha") } && !hasOverlap(recovered))
        #expect(mac.rootPages().last?.id == StarterDeck.recoveredPage.id && !mac.deck.needsRepair)
    }

    @Test func textWrittenOnAKeyMovedAndDeletedElsewhereEndsEqualOnBoth() {
        let (pad, mac) = pair(makeDeck([makePage(1)], [makeTile(10, 0, 0)]))
        mac.upsert(makeTile(10, 2, 0))
        pad.apply(DeckChange(mac.deck))
        mac.deleteTile(uuid(10))
        for title in ["a", "ab", "abc"] { var tile = pad.deck.tiles[0]; tile.content = keyContent(title); pad.upsert(tile) }
        let written = pad.deck.tiles[0]
        exchange(pad, mac)
        #expect(mac.deck.tiles.map(\.content) == [written.content] && !mac.deck.needsRepair)
    }

    // MARK: Limites

    @Test func pageWithMoreThanAHundredRowsDoesNotKeepDevicesTalking() {
        let tiles = (0..<108).map { makeTile(100 + $0, $0 % 12, $0 / 12) }
        let (a, _) = pair(makeDeck([makePage(1, columns: 12, rows: 9)], tiles))
        a.upsert(makePage(1, columns: 1, rows: 9))
        #expect(a.deck.pages[0].columns == 12 && a.tiles(on: uuid(1)).count == 108)

        // Cheia dos dois lados ao mesmo tempo: só a junção passa do limite.
        let full = makeDeck([makePage(1, columns: 1, rows: 100)], (0..<99).map { makeTile(100 + $0, 0, $0) })
        let (c, d) = pair(full)
        var sent = 0
        c.upsert(makeTile(10, 0, 99)); d.upsert(makeTile(11, 0, 99))
        c.onLocalChange = { sent += 1; d.apply($0) }
        d.onLocalChange = { sent += 1; c.apply($0) }
        exchange(c, d)
        #expect(c.deck.tiles.count == 101 && c.deck.pages[0].rows == 100 && sent == 0)
        c.upsert(makeTile(12, 0, 0))
        #expect(c.deck.tiles.count == 101)
    }

    @Test func excessiveDeckFromPeerIsRefusedAndDeepPagesStayFast() {
        let store = makeStore(makeDeck([makePage(1)])), before = store.deck
        var pages = (0..<401).map { _ in makePage(1) }
        for index in pages.indices { pages[index].id = UUID(); pages[index].parentID = index > 0 ? pages[index - 1].id : nil }
        var change = DeckChange()
        change.pages = pages
        store.apply(change)
        #expect(store.deck == before)
        change.pages = Array(pages.prefix(399))
        store.apply(change)
        let time = ContinuousClock().measure { #expect(store.rootPages().count > 1) }
        #expect(time < .seconds(1))
        #expect(store.rootPages().reduce(into: Set<UUID>()) { $0.formUnion(store.deck.subtree(of: $1.id)) }.count == 400)
        change = DeckChange()
        change.tiles = (0..<601).map { _ in var tile = makeTile(1, 0, 0); tile.id = UUID(); return tile }
        store.apply(change)
        #expect(store.deck.tiles.isEmpty)
    }
}
