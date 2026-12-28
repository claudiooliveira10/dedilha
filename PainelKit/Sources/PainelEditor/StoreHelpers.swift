import Foundation
import PainelModel
import PainelStore

extension DeckStore {
    /// Todas as páginas, cada uma seguida das que tem dentro.
    func orderedPages(under parent: UUID? = nil, depth: Int = 0) -> [(page: Page, depth: Int)] {
        (parent.map(childPages(of:)) ?? rootPages()).flatMap { [($0, depth)] + orderedPages(under: $0.id, depth: depth + 1) }
    }

    /// Páginas com a mesma mãe que `page`, pela ordem em que aparecem.
    func siblings(of page: Page) -> [Page] {
        let roots = rootPages()
        if roots.contains(where: { $0.id == page.id }) { return roots }
        return page.parentID.map(childPages(of:)) ?? []
    }

    /// Move a página `offset` lugares entre as irmãs, mudando a ordem do menor número possível de páginas.
    func movePage(_ page: Page, by offset: Int) {
        var row = siblings(of: page)
        guard let from = row.firstIndex(where: { $0.id == page.id }), row.indices.contains(from + offset) else { return }
        var moved = row.remove(at: from)
        let to = from + offset
        let before = to > 0 ? row[to - 1].order : row[to].order - 2
        let after = to < row.count ? row[to].order : before + 2
        moved.order = (before + after) / 2
        if before < moved.order, moved.order < after { return upsert(moved) }
        // Ordens iguais ou sem espaço entre elas: numera de novo.
        row.insert(moved, at: to)
        for (index, var item) in row.enumerated() where item.order != Double(index + 1) || item.id == moved.id {
            item.order = Double(index + 1)
            upsert(item)
        }
    }

    /// Junta uma tecla ou widget no primeiro lugar livre. Devolve o id e se a página teve de crescer; `nil` se já não cabe mais nada.
    @discardableResult func add(_ content: TileContent, to pageID: UUID, width: Int = 1, height: Int = 1) -> (id: UUID, grew: Bool)? {
        guard let page = deck.pages.first(where: { $0.id == pageID }) else { return nil }
        let width = min(width, page.columns), height = min(height, page.rows)
        let frame = freeFrame(on: pageID, width: width, height: height) ?? GridFrame(column: 0, row: page.rows - height, width: width, height: height)
        let tile = Tile(pageID: pageID, frame: frame, content: content, stamp: page.stamp)
        upsert(tile)
        guard deck.tiles.contains(where: { $0.id == tile.id }) else { return nil }
        return (tile.id, (deck.pages.first { $0.id == pageID }?.rows ?? page.rows) > page.rows)
    }
}
