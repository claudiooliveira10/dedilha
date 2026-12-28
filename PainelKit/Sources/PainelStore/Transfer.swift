import Foundation
import PainelModel

public enum DeckTransferError: LocalizedError, Equatable, Sendable {
    case notAPanel, newerVersion, damaged, tooLargeToImport, tooLargeToExport

    public var errorDescription: String? {
        switch self {
        case .notAPanel: String(localized: "This file is not a panel.", bundle: .module)
        case .newerVersion: String(localized: "This panel was made with a newer version of the app. Update the app and try again.", bundle: .module)
        case .damaged: String(localized: "This panel file is damaged. Nothing was changed.", bundle: .module)
        case .tooLargeToImport: String(localized: "This panel is too large to import. Nothing was changed.", bundle: .module)
        case .tooLargeToExport: String(localized: "This panel is too large to export. Remove some long notes or photos and try again.", bundle: .module)
        }
    }
}

private struct PanelFile: Codable {
    static let format = "pt.cooptec.painel.deck"
    static let maxFileSize = 100_000_000
    /// O painel inteiro viaja numa só mensagem entre aparelhos, limitada a 1 MiB.
    static let maxDeckSize = 900_000

    var format = PanelFile.format
    var deck: Deck
    var images: [String: Data]
}

private struct PanelFileHeader: Decodable {
    struct Schema: Decodable { var schema: Int }
    var format: String
    var deck: Schema
}

extension DeckStore {
    /// Imagens que o painel usa e este aparelho ainda não tem: não aparecem nem vão no ficheiro exportado.
    public func missingImages() -> [String] {
        guard let assets else { return [] }
        return deck.imageIDs.filter { !assets.containsImage($0) }.sorted()
    }

    /// O painel e as imagens que usa. Sem identificadores de aparelhos nem restos de coisas apagadas.
    public func exportData() throws -> Data {
        var copy = deck.laidOut
        let blank = Stamp(counter: 0, device: StarterDeck.device)
        copy.tombstones = [:]
        copy.tiles = copy.tiles.filter { copy.pages[id: $0.pageID] != nil }
        let parents = copy.effectiveParents
        for index in copy.pages.indices {
            copy.pages[index].parentID = parents[copy.pages[index].id]
            copy.pages[index].stamp = blank
        }
        for index in copy.tiles.indices { copy.tiles[index].stamp = blank; copy.tiles[index].placeStamp = blank }
        for index in copy.customThemes.indices { copy.customThemes[index].stamp = blank }
        copy.appearance.stamp = blank
        let images = Dictionary(uniqueKeysWithValues: copy.imageIDs.compactMap { id in assets?.data(for: .image(assetID: id)).map { (id, $0) } })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(PanelFile(deck: copy, images: images))
        let deckSize = try encoder.encode(copy).count
        guard data.count <= PanelFile.maxFileSize, deckSize <= PanelFile.maxDeckSize else { throw DeckTransferError.tooLargeToExport }
        return data
    }

    /// Substitui o painel pelo do ficheiro, numa só edição que se pode anular. O ficheiro é tratado como não fiável:
    /// ou passa todas as verificações, ou nada muda.
    public func importData(_ data: Data) throws {
        guard data.count <= PanelFile.maxFileSize else { throw DeckTransferError.tooLargeToImport }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(PanelFileHeader.self, from: data), header.format == PanelFile.format else { throw DeckTransferError.notAPanel }
        guard header.deck.schema <= Deck.currentSchema else { throw DeckTransferError.newerVersion }
        guard header.deck.schema == Deck.currentSchema, let file = try? decoder.decode(PanelFile.self, from: data) else { throw DeckTransferError.damaged }

        let ids = file.deck.pages.map(\.id) + file.deck.tiles.map(\.id) + file.deck.customThemes.map(\.id)
        let pageIDs = Set(file.deck.pages.map(\.id))
        guard !pageIDs.isEmpty, Set(ids).count == ids.count, file.deck.tiles.allSatisfy({ pageIDs.contains($0.pageID) }) else { throw DeckTransferError.damaged }
        guard file.deck.isWithinLimits() else { throw DeckTransferError.tooLargeToImport }

        var new = file.deck
        new.pages = new.pages.map(\.cleaned)
        new.tiles = new.tiles.map(\.cleaned)
        new.customThemes = new.customThemes.map(\.cleaned)
        new.appearance = new.appearance.cleaned
        guard let size = try? JSONEncoder().encode(new).count, size <= PanelFile.maxDeckSize else { throw DeckTransferError.tooLargeToImport }
        let tiles = Dictionary(grouping: new.tiles, by: \.pageID)
        guard new.pages.allSatisfy({ $0.laidOut(tiles[$0.id] ?? []).fits }) else { throw DeckTransferError.tooLargeToImport }

        let images = file.images.filter { new.imageIDs.contains($0.key) }
        guard images.allSatisfy({ AssetStore.isValid($0.value, for: .image(assetID: $0.key)) }) else { throw DeckTransferError.damaged }
        for (id, image) in images { try assets?.save(image, for: .image(assetID: id)) }

        replace(with: new)
    }
}
