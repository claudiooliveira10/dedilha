import Foundation
import PainelModel

struct Patch<T: Entity> {
    let id: UUID
    var before: T?
    var after: T?

    var reversed: Patch { Patch(id: id, before: after, after: before) }

    /// Só se desfaz o que ainda está como ficou: se o outro aparelho já mexeu, o trabalho dele fica.
    func applies(to current: [T]) -> Bool {
        switch (current[id: id], before) {
        case (nil, nil): true
        case let (now?, before?): now.hasSameContent(as: before)
        default: false
        }
    }

    static func diff(_ old: [T], _ new: [T]) -> [Patch] {
        let old = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { $1 }), new = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        return Set(old.keys).union(new.keys).compactMap { id in
            if let before = old[id], let after = new[id], before.hasSameContent(as: after) { return nil }
            return Patch(id: id, before: old[id], after: new[id])
        }
    }
}

/// Uma edição: o que mudou de `before` para `after`. Anular é aplicar a edição ao contrário, com `stamp` novo, e por isso também sincroniza.
struct Step {
    var pages: [Patch<Page>]
    var tiles: [Patch<Tile>]
    var themes: [Patch<CustomTheme>]
    var appearance: [Patch<Appearance>]

    init(from old: Deck, to new: Deck) {
        pages = Patch.diff(old.pages, new.pages)
        tiles = Patch.diff(old.tiles, new.tiles)
        themes = Patch.diff(old.customThemes, new.customThemes)
        appearance = Patch.diff([old.appearance], [new.appearance])
    }

    var isEmpty: Bool { pages.isEmpty && tiles.isEmpty && themes.isEmpty && appearance.isEmpty }

    var reversed: Step {
        var step = self
        step.pages = pages.map(\.reversed); step.tiles = tiles.map(\.reversed)
        step.themes = themes.map(\.reversed); step.appearance = appearance.map(\.reversed)
        return step
    }

    func applies(to deck: Deck) -> Bool {
        pages.contains { $0.applies(to: deck.pages) } || themes.contains { $0.applies(to: deck.customThemes) }
            || appearance.contains { $0.applies(to: [deck.appearance]) }
            || tiles.contains { $0.applies(to: deck.tiles) && hasPage($0, in: deck) }
    }

    func apply(to deck: inout Deck) {
        for patch in pages where patch.applies(to: deck.pages) { deck.pages[id: patch.id] = patch.after }
        for patch in tiles where patch.applies(to: deck.tiles) && hasPage(patch, in: deck) { deck.tiles[id: patch.id] = patch.after }
        for patch in themes where patch.applies(to: deck.customThemes) { deck.customThemes[id: patch.id] = patch.after }
        for patch in appearance where patch.applies(to: [deck.appearance]) { deck.appearance = patch.after ?? deck.appearance }
    }

    private func hasPage(_ patch: Patch<Tile>, in deck: Deck) -> Bool {
        guard let page = patch.after?.pageID else { return true }
        return deck.pages[id: page] != nil
    }

    /// Junta letras escritas de seguida numa só edição. Movimentos e tamanhos ficam sempre separados,
    /// e também o que o outro aparelho alterou pelo meio, para não ser desfeito.
    func absorbing(_ next: Step) -> Step? {
        guard count == 1, next.count == 1 else { return nil }
        if let a = tiles.first, let b = next.tiles.first, a.before?.frame != a.after?.frame || b.before?.frame != b.after?.frame { return nil }
        var merged = self
        let absorbed = Self.absorb(&merged.pages, next.pages) || Self.absorb(&merged.tiles, next.tiles)
            || Self.absorb(&merged.themes, next.themes) || Self.absorb(&merged.appearance, next.appearance)
        return absorbed ? merged : nil
    }

    private var count: Int { pages.count + tiles.count + themes.count + appearance.count }

    private static func absorb<T: Entity>(_ first: inout [Patch<T>], _ second: [Patch<T>]) -> Bool {
        guard let a = first.first, let b = second.first, a.id == b.id, a.before != nil, let after = b.after,
              let middle = a.after, b.before?.hasSameContent(as: middle) == true else { return false }
        first[0].after = after
        return true
    }
}
