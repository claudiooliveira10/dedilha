import Foundation
import PainelModel

/// Tudo o que se junta por `stamp`.
protocol Entity: Codable, Hashable {
    var id: UUID { get }
    var stamp: Stamp { get set }
    /// Versão dentro dos limites. Função pura: os dois aparelhos chegam ao mesmo resultado.
    var cleaned: Self { get }
    /// A alteração mais recente, seja do que for.
    var lastStamp: Stamp { get }
    func hasSameContent(as other: Self) -> Bool
    func merged(with other: Self) -> Self
    /// Mantém os `stamp` do que não mudou desde `old` e dá `stamp` ao resto. O que for anterior a `deletion` conta como mudado.
    mutating func restamp(changesFrom old: Self?, deletion: Stamp?, with stamp: Stamp)
}

extension Page: Entity {}
extension Tile: Entity {
    private struct Place: Encodable, Equatable { var pageID: UUID, frame: GridFrame }
    private var place: Place {
        get { Place(pageID: pageID, frame: frame) }
        set { pageID = newValue.pageID; frame = newValue.frame }
    }

    var lastStamp: Stamp { max(stamp, placeStamp) }

    func hasSameContent(as other: Tile) -> Bool { content == other.content && place == other.place }

    /// Conteúdo e lugar juntam-se à parte.
    func merged(with other: Tile) -> Tile {
        var tile = self
        if isNewer(other.content, other.stamp, than: content, stamp) { tile.content = other.content; tile.stamp = other.stamp }
        if isNewer(other.place, other.placeStamp, than: place, placeStamp) { tile.place = other.place; tile.placeStamp = other.placeStamp }
        return tile
    }

    mutating func restamp(changesFrom old: Tile?, deletion: Stamp?, with new: Stamp) {
        func isKept(_ stamp: Stamp) -> Bool { deletion.map { stamp > $0 } ?? true }
        stamp = if let old, old.content == content, isKept(old.stamp) { old.stamp } else { new }
        placeStamp = if let old, old.place == place, isKept(old.placeStamp) { old.placeStamp } else { new }
    }
}
extension CustomTheme: Entity {}
extension Appearance: Entity {
    var id: UUID { UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) }
}

extension Stamp {
    /// Acima disto o contador não é de uso real; aceitar valores maiores deixaria o relógio sem espaço para avançar.
    static let maxCounter: UInt64 = 1 << 62
}

/// Ganha o `stamp` maior; com `stamp` igual e conteúdo diferente, decide o conteúdo, para a ordem de chegada não contar.
private func isNewer<T: Encodable & Equatable>(_ new: T, _ newStamp: Stamp, than old: T, _ oldStamp: Stamp) -> Bool {
    if newStamp != oldStamp { return newStamp > oldStamp }
    return new != old && canonicalData(old).lexicographicallyPrecedes(canonicalData(new))
}

private func canonicalData(_ value: some Encodable) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(value)) ?? Data()
}

extension Entity {
    var lastStamp: Stamp { stamp }

    func hasSameContent(as other: Self) -> Bool {
        var other = other
        other.stamp = stamp
        return self == other
    }

    func merged(with other: Self) -> Self { isNewer(other, other.stamp, than: self, stamp) ? other : self }

    mutating func restamp(changesFrom old: Self?, deletion: Stamp?, with new: Stamp) {
        stamp = if let old, hasSameContent(as: old) { old.stamp } else { new }
    }
}

extension Array where Element: Entity {
    subscript(id id: UUID) -> Element? {
        get { first { $0.id == id } }
        set {
            let index = firstIndex { $0.id == id }
            switch (index, newValue) {
            case let (index?, value?): self[index] = value
            case let (index?, nil): remove(at: index)
            case let (nil, value?): append(value)
            case (nil, nil): break
            }
        }
    }

    func joined(with other: [Element], tombstones: [UUID: Stamp]) -> [Element] {
        var byID = Dictionary(map { ($0.id, $0) }, uniquingKeysWith: { $0.merged(with: $1) })
        for entity in other.map(\.cleaned) where entity.lastStamp.counter <= Stamp.maxCounter {
            byID[entity.id] = byID[entity.id]?.merged(with: entity) ?? entity
        }
        return byID.values.filter { entity in tombstones[entity.id].map { entity.lastStamp > $0 } ?? true }
    }
}

extension DeckChange {
    init(_ deck: Deck) {
        self.init()
        pages = deck.pages; tiles = deck.tiles; customThemes = deck.customThemes
        appearance = deck.appearance; tombstones = deck.tombstones
    }
}

extension Deck {
    /// Junção comutativa, associativa e idempotente. As marcas de apagado ficam para sempre,
    /// mesmo quando a entidade volta (anular), senão uma cópia antiga podia ressuscitá-la.
    func joined(with change: DeckChange) -> Deck {
        var result = self
        result.tombstones.merge(change.tombstones.filter { $0.value.counter <= Stamp.maxCounter }, uniquingKeysWith: max)
        result.pages = pages.joined(with: change.pages, tombstones: result.tombstones).sorted { ($0.order, $0.id) < ($1.order, $1.id) }
        result.tiles = tiles.joined(with: change.tiles, tombstones: result.tombstones).sorted { $0.id < $1.id }
        result.customThemes = customThemes.joined(with: change.customThemes, tombstones: result.tombstones)
            .sorted { ($0.theme.name, $0.id) < ($1.theme.name, $1.id) }
        if let appearance = [appearance].joined(with: change.appearance.map { [$0] } ?? [], tombstones: [:]).first {
            result.appearance = appearance
        }
        return result
    }

    /// Cópia limpa e ordenada de um documento vindo de um ficheiro.
    var normalized: Deck {
        Deck(pages: [], tiles: [], appearance: appearance.cleaned).joined(with: DeckChange(self))
    }

    var highestCounter: UInt64 {
        let entities = pages.map(\.stamp) + tiles.map(\.lastStamp) + customThemes.map(\.stamp) + [appearance.stamp]
        return (entities + tombstones.values).map(\.counter).max() ?? 0
    }
}
