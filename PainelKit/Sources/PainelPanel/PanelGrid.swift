import CoreGraphics
import Foundation
import PainelModel

/// Medidas da grelha numa dada área. Usa a disposição guardada sempre que as teclas ficam com boa proporção;
/// senão (iPad ao alto, Split View, janela estreita) redistribui-as por outro número de colunas, pela mesma ordem.
struct PanelGrid: Equatable {
    let columns: Int, rows: Int
    let frames: [UUID: GridFrame]
    let cell: CGSize
    let gap: CGFloat
    /// Canto da primeira célula: a grelha fica centrada na área.
    let origin: CGPoint
    /// Área total; mais alta do que o ecrã quando é preciso deslizar.
    let content: CGSize
    let isReflowed: Bool

    static let smallestSide: CGFloat = 60
    private static let largestSide: CGFloat = 260
    private static let widest: CGFloat = 1.6, tallest: CGFloat = 1.4

    /// `keepsLayout`: mostra sempre a disposição guardada. É o que se usa a editar, para arrastar sobre a grelha verdadeira.
    init(page: Page, tiles: [Tile], size: CGSize, spacing: CGFloat, keepsLayout: Bool) {
        let stored = Candidate(
            columns: max(1, page.columns), rows: max(1, page.rows, tiles.map { $0.frame.row + $0.frame.height }.max() ?? 1),
            frames: Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, $0.frame) }), size: size, spacing: spacing)
        var chosen = stored
        if !keepsLayout, !tiles.isEmpty, !stored.isComfortable {
            chosen = (1...12).map { Candidate(packing: tiles, columns: $0, size: size, spacing: spacing) }
                .filter { $0.columns == 1 || $0.free.width >= Self.smallestSide }
                .max { a, b in
                    a.score != b.score ? a.score < b.score : abs(a.columns - page.columns) > abs(b.columns - page.columns)
                } ?? stored
            if chosen.score <= stored.score { chosen = stored }
        }
        isReflowed = chosen.frames != stored.frames
        columns = chosen.columns; rows = chosen.rows; frames = chosen.frames; gap = chosen.gap

        var cell = chosen.fitted
        // Demasiadas linhas para a altura: as teclas ficam com um tamanho confortável e a página desliza.
        if chosen.free.height < Self.smallestSide {
            cell = CGSize(width: min(chosen.free.width, Self.largestSide), height: max(Self.smallestSide, min(chosen.free.width * 0.8, 100)))
        }
        self.cell = cell
        let used = CGSize(width: Self.length(columns, cell.width, gap), height: Self.length(rows, cell.height, gap))
        content = CGSize(width: size.width, height: max(size.height, used.height))
        origin = CGPoint(x: max(0, (size.width - used.width) / 2), y: max(0, (content.height - used.height) / 2))
    }

    func rect(_ frame: GridFrame) -> CGRect {
        CGRect(x: origin.x + CGFloat(frame.column) * (cell.width + gap), y: origin.y + CGFloat(frame.row) * (cell.height + gap),
               width: Self.length(frame.width, cell.width, gap), height: Self.length(frame.height, cell.height, gap))
    }

    /// Quantas células representa um arrasto.
    func steps(_ translation: CGSize) -> (columns: Int, rows: Int) {
        (Int((translation.width / (cell.width + gap)).rounded()), Int((translation.height / (cell.height + gap)).rounded()))
    }

    private static func length(_ count: Int, _ side: CGFloat, _ gap: CGFloat) -> CGFloat {
        CGFloat(count) * side + CGFloat(count - 1) * gap
    }

    private struct Candidate {
        let columns: Int, rows: Int
        let frames: [UUID: GridFrame]
        let gap: CGFloat
        /// Célula que enche a área toda, sem cuidar da proporção.
        let free: CGSize

        init(columns: Int, rows: Int, frames: [UUID: GridFrame], size: CGSize, spacing: CGFloat) {
            self.columns = columns; self.rows = rows; self.frames = frames
            let tightest = min(size.width / CGFloat(columns), size.height / CGFloat(rows))
            gap = min(spacing, max(4, tightest * 0.14))
            free = CGSize(width: max(1, (size.width - CGFloat(columns - 1) * gap) / CGFloat(columns)),
                          height: max(1, (size.height - CGFloat(rows - 1) * gap) / CGFloat(rows)))
        }

        /// Arruma as peças pela ordem de leitura, cada uma no primeiro lugar livre.
        init(packing tiles: [Tile], columns: Int, size: CGSize, spacing: CGFloat) {
            var frames: [UUID: GridFrame] = [:], taken = Set<Int>(), rows = 1
            for tile in tiles {
                let width = min(tile.frame.width, columns), height = tile.frame.height
                var slot = 0
                while true {
                    let column = slot % columns, row = slot / columns
                    let cells = (row..<row + height).flatMap { r in (column..<column + width).map { r * columns + $0 } }
                    if column + width <= columns, taken.isDisjoint(with: cells) {
                        taken.formUnion(cells)
                        frames[tile.id] = GridFrame(column: column, row: row, width: width, height: height)
                        rows = max(rows, row + height)
                        break
                    }
                    slot += 1
                }
            }
            self.init(columns: columns, rows: rows, frames: frames, size: size, spacing: spacing)
        }

        /// Célula com proporção e tamanho limitados.
        var fitted: CGSize {
            CGSize(width: min(free.width, free.height * PanelGrid.widest, PanelGrid.largestSide),
                   height: min(free.height, free.width * PanelGrid.tallest, PanelGrid.largestSide))
        }

        var isComfortable: Bool {
            let ratio = free.width / free.height
            return min(free.width, free.height) >= PanelGrid.smallestSide && ratio >= 1 / PanelGrid.tallest && ratio <= PanelGrid.widest * 1.15
        }

        var score: CGFloat { min(fitted.width, fitted.height, 200) }
    }
}
