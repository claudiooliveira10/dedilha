import Foundation
import PainelModel

extension Tile {
    static func readingOrder(_ a: Tile, _ b: Tile) -> Bool { (a.frame.row, a.frame.column) < (b.frame.row, b.frame.column) }
}

extension Page {
    func contains(_ frame: GridFrame) -> Bool {
        frame.column >= 0 && frame.row >= 0 && frame.column + frame.width <= columns && frame.row + frame.height <= rows
    }

    /// Encosta a moldura à grelha, reduzindo-a se for maior do que a página.
    func fitting(_ frame: GridFrame) -> GridFrame {
        let width = frame.width.clamped(to: 1...columns), height = frame.height.clamped(to: 1...rows)
        return GridFrame(column: frame.column.clamped(to: 0...columns - width), row: frame.row.clamped(to: 0...rows - height), width: width, height: height)
    }

    /// Lugar livre mais próximo de `frame`; em empate, o primeiro pela ordem de leitura.
    func nearestFree(to frame: GridFrame, avoiding taken: [GridFrame]) -> GridFrame? {
        guard frame.width <= columns, frame.height <= rows else { return nil }
        var best: (frame: GridFrame, distance: Int)?
        for row in 0...rows - frame.height {
            for column in 0...columns - frame.width {
                let dx = column - frame.column, dy = row - frame.row, distance = dx * dx + dy * dy
                if let best, best.distance <= distance { continue }
                let candidate = GridFrame(column: column, row: row, width: frame.width, height: frame.height)
                if !taken.contains(where: candidate.intersects) { best = (candidate, distance) }
            }
        }
        return best?.frame
    }

    /// Disposição sem sobreposições. É função só do documento, por isso dois aparelhos com os mesmos dados mostram o mesmo.
    /// Quem já cabia e estava lá primeiro fica; os outros vão para o lugar livre mais próximo e, se não houver, a página ganha linhas.
    /// No limite de linhas, o que sobra fica na última, por cima do que lá está, e `fits` é falso.
    func laidOut(_ tiles: [Tile]) -> (page: Page, tiles: [Tile], fits: Bool) {
        var page = self, taken: [GridFrame] = [], placed: [Tile] = [], fits = true
        let ordered = tiles.map { (tile: $0, fits: contains($0.frame)) }.sorted { a, b in
            if a.fits != b.fits { return a.fits }
            return a.tile.placeStamp != b.tile.placeStamp ? a.tile.placeStamp < b.tile.placeStamp : a.tile.id < b.tile.id
        }
        for var tile in ordered.map(\.tile) {
            tile.frame.width = min(tile.frame.width, columns)
            tile.frame.column = tile.frame.column.clamped(to: 0...columns - tile.frame.width)
            if !page.contains(tile.frame) || taken.contains(where: tile.frame.intersects) {
                if let free = page.nearestFree(to: tile.frame, avoiding: taken) {
                    tile.frame = free
                } else if page.rows + tile.frame.height <= Limits.rows.upperBound {
                    tile.frame.row = page.rows
                    page.rows += tile.frame.height
                } else {
                    tile.frame.row = max(0, page.rows - tile.frame.height)
                    fits = false
                }
            }
            taken.append(tile.frame)
            placed.append(tile)
        }
        return (page, placed.sorted(by: Tile.readingOrder), fits)
    }

    /// Desvia as teclas `hit` para `frame` poder ocupar o seu lugar: primeiro troca com o lugar antigo, depois o livre mais próximo.
    func makingRoom(for frame: GridFrame, from old: GridFrame, moving hit: [Tile], around rest: [Tile]) -> [Tile]? {
        var taken = rest.map(\.frame) + [frame], moved: [Tile] = []
        for var tile in hit.sorted(by: Tile.readingOrder) {
            var swapped = tile.frame
            swapped.column += old.column - frame.column
            swapped.row += old.row - frame.row
            if contains(swapped), !taken.contains(where: swapped.intersects) {
                tile.frame = swapped
            } else if let free = nearestFree(to: tile.frame, avoiding: taken) {
                tile.frame = free
            } else {
                return nil
            }
            taken.append(tile.frame)
            moved.append(tile)
        }
        return moved
    }
}

extension Deck {
    /// O documento tal como se vê: disposição de todas as páginas resolvida.
    var laidOut: Deck {
        var result = self
        let byPage = Dictionary(grouping: tiles, by: \.pageID)
        var frames: [UUID: GridFrame] = [:]
        result.pages = pages.map { page in
            let layout = page.laidOut(byPage[page.id] ?? [])
            for tile in layout.tiles { frames[tile.id] = tile.frame }
            return layout.page
        }
        for index in result.tiles.indices {
            if let frame = frames[result.tiles[index].id] { result.tiles[index].frame = frame }
        }
        return result
    }

    /// Página-mãe a usar de facto, por página; sem entrada = primeiro nível. Edições simultâneas podem deixar uma mãe apagada
    /// ou um ciclo: nesses casos a página (num ciclo, a de menor id) passa ao primeiro nível, para nunca desaparecer.
    /// O mesmo acontece às que estão abaixo de `Limits.levels`.
    var effectiveParents: [UUID: UUID] {
        let parents = Dictionary(pages.map { ($0.id, $0.parentID) }, uniquingKeysWith: { $1 })
        func effectiveParent(of id: UUID) -> UUID? {
            guard let parentID = parents[id] ?? nil, parents[parentID] != nil else { return nil }
            var seen = [id], next: UUID? = parentID
            while let current = next, let ancestor = parents[current] {
                if current == id { return seen.min() == id ? nil : parentID }
                if seen.contains(current) { break }
                seen.append(current)
                if seen.count > Limits.levels { return nil }
                next = ancestor
            }
            return parentID
        }
        return pages.reduce(into: [:]) { $0[$1.id] = effectiveParent(of: $1.id) }
    }

    func children(of id: UUID?) -> [Page] {
        let parents = effectiveParents
        return pages.filter { parents[$0.id] == id }
    }

    /// A própria página e tudo o que está dentro dela.
    func subtree(of id: UUID) -> Set<UUID> {
        let children = Dictionary(grouping: effectiveParents, by: \.value)
        var result: Set<UUID> = [id], pending = [id]
        while let next = pending.popLast() {
            for child in children[next] ?? [] where result.insert(child.key).inserted { pending.append(child.key) }
        }
        return result
    }

    /// Teclas postas por um aparelho numa página que o outro apagou: passam para uma página própria, igual nos dois.
    mutating func recoverOrphans() {
        let known = Set(pages.map(\.id)), page = StarterDeck.recoveredPage
        for index in tiles.indices where !known.contains(tiles[index].pageID) {
            tiles[index].pageID = page.id
            if pages[id: page.id] == nil { pages.append(page) }
        }
    }

    /// Precisa de uma edição que o corrija: sem páginas, com teclas sem página, com conteúdo a mais para a página,
    /// ou com teclas de que só o conteúdo ou só o lugar é posterior a terem sido apagadas (o resto pode diferir entre aparelhos).
    var needsRepair: Bool {
        let known = Set(pages.map(\.id))
        return pages.isEmpty || laidOut.pages != pages || tiles.contains { tile in
            !known.contains(tile.pageID) || tombstones[tile.id].map { min(tile.stamp, tile.placeStamp) <= $0 } == true
        }
    }

    func isWithinLimits(times factor: Int = 1) -> Bool {
        pages.count <= Limits.pages * factor
            && Dictionary(grouping: tiles, by: \.pageID).values.allSatisfy { $0.count <= Limits.tilesPerPage * factor }
    }

    var imageIDs: Set<String> {
        var ids = Set<String>()
        func add(_ icon: TileIcon) { if case .image(let id) = icon { ids.insert(id) } }
        for page in pages { add(page.icon) }
        for tile in tiles {
            switch tile.content {
            case .key(let key): add(key.icon)
            case .widget(let widget):
                ids.formUnion((widget.options[WidgetOption.photos] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
            }
        }
        return ids.filter(AssetStore.isImageID)
    }
}
