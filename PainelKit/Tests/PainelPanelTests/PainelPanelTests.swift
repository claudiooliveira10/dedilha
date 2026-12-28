import Foundation
import PainelModel
import PainelStore
import SwiftUI
import Testing
@testable import PainelPanel
@testable import PainelThemes

private let device = UUID()
private func tile(_ column: Int, _ row: Int, _ width: Int = 1, _ height: Int = 1, page: UUID = UUID()) -> Tile {
    Tile(pageID: page, frame: GridFrame(column: column, row: row, width: width, height: height),
         content: .key(KeyTile(title: "k", icon: .symbol("star"), action: .none)), stamp: Stamp(counter: 1, device: device))
}
private func page(_ columns: Int = 6, _ rows: Int = 4) -> Page {
    Page(name: "p", icon: .symbol("star"), order: 1, columns: columns, rows: rows, stamp: Stamp(counter: 1, device: device))
}
private func full(_ columns: Int = 6, _ rows: Int = 4) -> [Tile] {
    (0..<rows).flatMap { row in (0..<columns).map { tile($0, row) } }
}

@Suite struct GridTests {
    static let sizes: [CGSize] = [
        CGSize(width: 1336, height: 930), CGSize(width: 990, height: 1270), CGSize(width: 1160, height: 740), CGSize(width: 800, height: 1100),
        CGSize(width: 560, height: 740), CGSize(width: 340, height: 1100), CGSize(width: 288, height: 480), CGSize(width: 700, height: 380), CGSize(width: 2500, height: 1300),
    ]

    @Test(arguments: sizes) func everythingFitsWithoutOverlap(size: CGSize) {
        let tiles = [tile(0, 0, 2, 2), tile(2, 0, 4, 1)] + (0..<4).map { tile($0 + 2, 1) } + (2..<4).flatMap { r in (0..<6).map { tile($0, r) } }
        for keeps in [true, false] {
            let grid = PanelGrid(page: page(), tiles: tiles, size: size, spacing: 14, keepsLayout: keeps)
            let rects = tiles.compactMap { grid.frames[$0.id].map(grid.rect) }
            #expect(rects.count == tiles.count)
            for (i, rect) in rects.enumerated() {
                #expect(rect.minX >= -0.01 && rect.minY >= -0.01 && rect.maxX <= grid.content.width + 0.01 && rect.maxY <= grid.content.height + 0.01)
                #expect(rects[(i + 1)...].allSatisfy { !$0.insetBy(dx: 0.1, dy: 0.1).intersects(rect) })
            }
            if keeps { #expect(!grid.isReflowed) } else { #expect(min(grid.cell.width, grid.cell.height) >= 44) }
        }
    }

    @Test func landscapeKeepsTheSavedLayoutAndPortraitReflows() {
        #expect(!PanelGrid(page: page(), tiles: full(), size: CGSize(width: 1160, height: 740), spacing: 14, keepsLayout: false).isReflowed)
        let portrait = PanelGrid(page: page(), tiles: full(), size: CGSize(width: 800, height: 1100), spacing: 14, keepsLayout: false)
        #expect(portrait.isReflowed && portrait.columns == 4 && portrait.rows == 6)
        #expect(portrait.content.height == 1100)
    }

    @Test func reflowKeepsReadingOrder() {
        let tiles = full()
        let grid = PanelGrid(page: page(), tiles: tiles, size: CGSize(width: 400, height: 1100), spacing: 14, keepsLayout: false)
        let order = tiles.compactMap { grid.frames[$0.id] }.map { $0.row * grid.columns + $0.column }
        #expect(order == order.sorted())
    }

    @Test func manyRowsScrollInsteadOfShrinking() {
        let grid = PanelGrid(page: page(6, 40), tiles: full(6, 40), size: CGSize(width: 1000, height: 700), spacing: 14, keepsLayout: true)
        #expect(grid.content.height > 700 && grid.cell.height >= PanelGrid.smallestSide)
    }
}

@MainActor @Suite struct EditingTests {
    /// O que o arrasto mostra tem de ser o que o `DeckStore` faz ao largar.
    @Test func previewMatchesTheStore() throws {
        var random = SystemRandomNumberGenerator(), refused = 0, displaced = 0
        for _ in 0..<150 {
            let store = DeckStore.demo()
            let page = try #require(store.rootPages().randomElement(using: &random))
            for tile in store.tiles(on: page.id) where Int.random(in: 0..<5, using: &random) == 0 { store.deleteTile(tile.id) }
            let before = store.tiles(on: page.id)
            var tile = try #require(before.randomElement(using: &random))
            let change: TileChange = switch Int.random(in: 0..<3, using: &random) {
            case 0: .move(columns: .random(in: -5...5, using: &random), rows: .random(in: -3...3, using: &random))
            case 1: .resize(columns: .random(in: -2...3, using: &random), rows: .random(in: -2...3, using: &random))
            default: .resizeFromStart(columns: .random(in: -3...2, using: &random), rows: .random(in: -3...2, using: &random))
            }
            let target = change.applied(to: tile.frame, columns: page.columns, rows: page.rows)
            let preview = rearranged(tile, to: target, in: page, tiles: before)
            var expected = Dictionary(uniqueKeysWithValues: before.map { ($0.id, $0.frame) })
            if let preview {
                expected.merge(preview) { $1 }
                expected[tile.id] = target
                if !preview.isEmpty { displaced += 1 }
            } else { refused += 1 }
            tile.frame = target
            store.upsert(tile)
            #expect(Dictionary(uniqueKeysWithValues: store.tiles(on: page.id).map { ($0.id, $0.frame) }) == expected, "\(change)")
        }
        #expect(refused > 0 && displaced > 0)
    }

    @Test func changesStayInsideTheGrid() {
        let frame = GridFrame(column: 4, row: 2, width: 2, height: 2)
        #expect(TileChange.move(columns: 9, rows: 9).applied(to: frame, columns: 6, rows: 4) == frame)
        #expect(TileChange.resize(columns: -9, rows: -9).applied(to: frame, columns: 6, rows: 4) == GridFrame(column: 4, row: 2))
        #expect(TileChange.resizeFromStart(columns: 9, rows: -9).applied(to: frame, columns: 6, rows: 4) == GridFrame(column: 5, row: 0, width: 1, height: 4))
        // Encostada à direita, "mais larga" cresce para a esquerda.
        #expect(TileChange.step(.resize(columns: 1, rows: 0), on: frame, columns: 6, rows: 4) == GridFrame(column: 3, row: 2, width: 3, height: 2))
        #expect(TileChange.step(.resize(columns: 1, rows: 0), on: GridFrame(column: 0, row: 0, width: 6), columns: 6, rows: 4).width == 6)
    }
}

@MainActor @Suite struct FeedbackTests {
    @Test func onlyNewResultsAreShownAndTheyExpire() async throws {
        let feedback = PanelFeedback { _ in .milliseconds(60) }
        let a = UUID(), b = UUID()
        feedback.update(from: [a: .done], to: [a: .done, b: .failed(.notConnected)])
        #expect(feedback.shown == [b: .failed(.notConnected)])
        #expect(feedback.notice?.symbol == "wifi.slash")
        for _ in 0..<200 where !feedback.shown.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(feedback.shown.isEmpty)
    }

    @Test func runningBecomesTheFinalResultAndRemovalClears() {
        let feedback = PanelFeedback(), id = UUID()
        feedback.update(from: [:], to: [id: .running])
        #expect(feedback.shown[id]?.status == .running && feedback.notice == nil)
        feedback.update(from: [id: .running], to: [id: .needsPermission(.automationMusic)])
        #expect(feedback.shown[id]?.status == .warning && feedback.notice != nil)
        feedback.update(from: [id: .needsPermission(.automationMusic)], to: [:])
        #expect(feedback.shown.isEmpty)
    }

    @Test func everyFailureSaysWhatHappenedAndWhatToDo() {
        for failure in [ActionFailure.notConnected, .appNotFound, .invalidURL, .shortcutNotFound, .noPlayer, .unsupportedDevice, .timedOut, .unknown] {
            let notice = ActionOutcome.failed(failure).notice
            #expect(notice?.title.isEmpty == false && notice?.advice.isEmpty == false)
        }
        #expect(ActionOutcome.needsPermission(.automationSpotify).notice?.advice.contains("Spotify") == true)
    }

    @Test func nestedSequencesKeepTheirOrderAndDelays() {
        let page = UUID()
        let inner = DeckAction.sequence([ActionStep(action: .volume(.up), delayAfter: 1), ActionStep(action: .openPage(page), delayAfter: 2)])
        let steps = DeckAction.sequence([ActionStep(action: inner, delayAfter: 3), ActionStep(action: .goBack)]).flattened
        #expect(steps.map(\.action) == [.volume(.up), .openPage(page), .goBack])
        #expect(steps.map(\.delayAfter) == [1, 5, 0])
    }
}

@MainActor @Suite struct KeyLabelTests {
    /// Num iPad de 11 polegadas, o ícone de uma app ocupa uma parte visível da célula em qualquer forma redonda.
    @Test(arguments: [KeyShape.capsula, .circulo]) func appIconsStayLargeInRoundShapes(shape: KeyShape) {
        let cell = CGSize(width: 182, height: 176), insets = TileShape(shape).contentInsets(in: cell)
        let inside = CGSize(width: cell.width - insets.leading - insets.trailing, height: cell.height - insets.top - insets.bottom)
        let side = keyIconSide(inside, shape: shape, isApp: true, hasTitle: true, isLargeText: false)
        #expect(side / cell.width >= 0.37)
        #expect(side < inside.height * 0.7, "fica espaço para o título")
        #expect(keyIconSide(inside, shape: shape, isApp: true, hasTitle: true, isLargeText: true) < side * 0.6)
    }

    @Test func aKeyWithoutATitleSaysWhatItDoes() {
        func spoken(_ action: DeckAction, title: String = "") -> String { KeyTile(title: title, icon: .symbol("star"), action: action).spokenTitle }
        #expect(spoken(.openApp(bundleID: "a", name: "Mail")) == "Mail" && spoken(.volume(.up), title: "Mais") == "Mais")
        let names = [DeckAction.none, .volume(.up), .volume(.down), .volume(.toggleMute), .toggleMicMute, .media(.next), .goBack].map { spoken($0) }
        #expect(Set(names).count == names.count && !names.contains(""))
    }
}
