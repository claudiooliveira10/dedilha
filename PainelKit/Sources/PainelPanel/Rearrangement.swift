import PainelModel
import Foundation

/// Mudança de lugar ou de tamanho de uma peça, em passos de célula.
enum TileChange: Hashable {
    case move(columns: Int, rows: Int)
    /// Pega de baixo à direita.
    case resize(columns: Int, rows: Int)
    /// Pega de cima à esquerda: o canto oposto fica no lugar.
    case resizeFromStart(columns: Int, rows: Int)

    func applied(to frame: GridFrame, columns: Int, rows: Int) -> GridFrame {
        var result = frame
        switch self {
        case .move(let dx, let dy):
            result.column = clamp(frame.column + dx, 0, columns - frame.width)
            result.row = clamp(frame.row + dy, 0, rows - frame.height)
        case .resize(let dx, let dy):
            result.width = clamp(frame.width + dx, 1, columns - frame.column)
            result.height = clamp(frame.height + dy, 1, min(rows - frame.row, 12))
        case .resizeFromStart(let dx, let dy):
            result.column = clamp(frame.column + dx, 0, frame.column + frame.width - 1)
            result.row = clamp(frame.row + dy, max(0, frame.row + frame.height - 12), frame.row + frame.height - 1)
            result.width = frame.column + frame.width - result.column
            result.height = frame.row + frame.height - result.row
        }
        return result
    }

    /// Passo pedido por teclado, menu ou VoiceOver. Uma peça encostada ao fim cresce para o outro lado.
    static func step(_ change: TileChange, on frame: GridFrame, columns: Int, rows: Int) -> GridFrame {
        let result = change.applied(to: frame, columns: columns, rows: rows)
        guard result == frame, case .resize(let dx, let dy) = change, dx > 0 || dy > 0 else { return result }
        return TileChange.resizeFromStart(columns: -dx, rows: -dy).applied(to: frame, columns: columns, rows: rows)
    }

    private func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int { max(low, min(value, high)) }
}

/// Lugar das outras peças se `tile` passar para `target`, ou `nil` se não houver espaço.
/// Segue a regra de `DeckStore.upsert(_:)`, para o arrasto mostrar o que vai mesmo acontecer; um teste confirma que coincidem.
func rearranged(_ tile: Tile, to target: GridFrame, in page: Page, tiles: [Tile]) -> [UUID: GridFrame]? {
    let others = tiles.filter { $0.id != tile.id }
    let hit = others.filter { $0.frame.intersects(target) }
    var taken = others.filter { !$0.frame.intersects(target) }.map(\.frame) + [target]
    var moved: [UUID: GridFrame] = [:]
    for other in hit.sorted(by: { ($0.frame.row, $0.frame.column) < ($1.frame.row, $1.frame.column) }) {
        var place = other.frame
        place.column += tile.frame.column - target.column
        place.row += tile.frame.row - target.row
        if !page.holds(place) || taken.contains(where: place.intersects) {
            guard let free = page.nearestFree(to: other.frame, avoiding: taken) else { return nil }
            place = free
        }
        taken.append(place)
        moved[other.id] = place
    }
    return moved
}

private extension Page {
    func holds(_ frame: GridFrame) -> Bool {
        frame.column >= 0 && frame.row >= 0 && frame.column + frame.width <= columns && frame.row + frame.height <= rows
    }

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
}
