import Foundation
import ImageIO
import PainelModel
import Testing
@testable import PainelStore

@MainActor @Suite struct TransferTests {
    @Test func exportedPanelOpensOnAnotherDeviceWithItsImages() throws {
        let folders = [temporaryFolder(), temporaryFolder()]
        defer { folders.forEach { try? FileManager.default.removeItem(at: $0) } }
        let assets = folders.map(AssetStore.init)
        let image = try assets[0].store(imageData: makeImage(width: 64, height: 64, type: .png))
        var tile = makeTile(10, 0, 0)
        tile.content = .key(KeyTile(title: "k", icon: .image(assetID: image), action: .none))
        let source = DeckStore(deck: makeDeck([makePage(1), makePage(2, parent: 1)], [tile]), device: uuid(200), file: nil, assets: assets[0])
        source.deletePage(uuid(2))
        let data = try source.exportData()
        #expect(!String(decoding: data, as: UTF8.self).contains(uuid(200).uuidString))

        let target = DeckStore(deck: StarterDeck.make(), device: uuid(201), file: nil, assets: assets[1])
        let before = target.deck
        try target.importData(data)
        #expect(target.deck.pages.map(\.name) == ["P1"] && target.deck.tiles.count == 1)
        #expect(assets[1].data(for: .image(assetID: image)) == assets[0].data(for: .image(assetID: image)))
        target.undo()
        #expect(target.deck.pages.map(\.name) == before.pages.map(\.name) && target.deck.tiles.count == before.tiles.count)
    }

    private func changed(_ edit: (inout [String: Any], inout [String: Any]) -> Void) throws -> Data {
        let data = try makeStore(makeDeck([makePage(1)], [makeTile(10, 0, 0)])).exportData()
        var file = try JSONSerialization.jsonObject(with: data) as! [String: Any], deck = file["deck"] as! [String: Any]
        edit(&file, &deck)
        file["deck"] = deck
        return try JSONSerialization.data(withJSONObject: file)
    }

    @Test func badFilesChangeNothing() throws {
        let store = makeStore(makeDeck([makePage(7)])), before = store.deck
        let cases: [(Data, DeckTransferError)] = [
            (Data("lixo".utf8), .notAPanel),
            (Data(#"{"format":"outro","deck":{"schema":1}}"#.utf8), .notAPanel),
            (try changed { $1["schema"] = 2 }, .newerVersion),
            (try changed { $1["schema"] = 0 }, .damaged),
            (try changed { $1["pages"] = [] as [Any] }, .damaged),
            (try changed { $1["tiles"] = ($1["tiles"] as! [Any]) + ($1["tiles"] as! [Any]) }, .damaged),
            (try changed { _, deck in
                var tiles = deck["tiles"] as! [[String: Any]]
                tiles[0]["pageID"] = UUID().uuidString
                deck["tiles"] = tiles
            }, .damaged),
            (try changed { _, deck in
                let tile = (deck["tiles"] as! [[String: Any]])[0]
                deck["tiles"] = (0..<6_000).map { _ in tile.merging(["id": UUID().uuidString]) { $1 } }
            }, .tooLargeToImport),
            (try changed { _, deck in
                let page = (deck["pages"] as! [[String: Any]])[0]
                deck["pages"] = [page] + (0..<200).map { _ in page.merging(["id": UUID().uuidString]) { $1 } }
            }, .tooLargeToImport),
            (try changed { _, deck in
                let tile = (deck["tiles"] as! [[String: Any]])[0]
                deck["tiles"] = (0..<301).map { _ in tile.merging(["id": UUID().uuidString]) { $1 } }
            }, .tooLargeToImport),
            (try changed { _, deck in
                let tile = (deck["tiles"] as! [[String: Any]])[0]
                deck["tiles"] = (0..<101).map { _ in tile.merging(["id": UUID().uuidString]) { $1 } }
                deck["pages"] = (deck["pages"] as! [[String: Any]]).map { $0.merging(["columns": 1]) { $1 } }
            }, .tooLargeToImport),
            (Data(String(repeating: "[", count: 200_000).utf8), .notAPanel),
        ]
        for (data, error) in cases { #expect(throws: error) { try store.importData(data) } }
        #expect(store.deck == before && !store.canUndo)
    }

    @Test func missingImagesAreNamedUntilTheyArrive() throws {
        let folders = [temporaryFolder(), temporaryFolder()]
        defer { folders.forEach { try? FileManager.default.removeItem(at: $0) } }
        let pad = AssetStore(directory: folders[0]), mac = AssetStore(directory: folders[1])
        let image = try pad.store(imageData: makeImage(width: 8, height: 8, type: .png))
        var tile = makeTile(10, 0, 0)
        tile.content = .widget(WidgetTile(kind: .photo, options: [WidgetOption.photos: image]))
        let store = DeckStore(deck: makeDeck([makePage(1)], [tile]), device: uuid(200), file: nil, assets: mac)
        #expect(store.missingImages() == [image])
        try mac.save(try #require(pad.data(for: .image(assetID: image))), for: .image(assetID: image))
        #expect(store.missingImages().isEmpty)
    }

    @Test func importRefusesImageThatDoesNotMatchItsName() throws {
        let id = String(repeating: "a", count: 64)
        let data = try changed { file, deck in
            var pages = deck["pages"] as! [[String: Any]]
            pages[0]["icon"] = ["image": ["assetID": id]]
            deck["pages"] = pages
            file["images"] = [id: makeImage(width: 8, height: 8, type: .png).base64EncodedString()]
        }
        #expect(throws: DeckTransferError.damaged) { try makeStore(makeDeck([makePage(7)])).importData(data) }
    }
}

@Suite struct AssetTests {
    @Test func photoIsReducedAndLosesItsLocation() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AssetStore(directory: folder)
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 41.2, kCGImagePropertyGPSLatitudeRef: "N"]
        let photo = makeImage(width: 4_000, height: 3_000, type: .jpeg, noise: true, properties: [kCGImagePropertyGPSDictionary: gps])
        #expect(imageInfo(photo)[kCGImagePropertyGPSDictionary] != nil)
        let id = try store.store(imageData: photo)
        let saved = try #require(store.data(for: .image(assetID: id))), info = imageInfo(saved)
        #expect(saved.count <= AssetStore.maxStoredSize && info[kCGImagePropertyGPSDictionary] == nil)
        #expect((info[kCGImagePropertyPixelWidth] as! Int) <= 1_600)
        #expect(try store.store(imageData: photo) == id)
        try AssetStore(directory: folder.appending(path: "outro")).save(saved, for: .image(assetID: id))
    }

    @Test func transparencyIsKeptAndSmallImagesAreNotEnlarged() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AssetStore(directory: folder)
        let id = try store.store(imageData: makeImage(width: 40, height: 20, type: .png, alpha: true))
        let info = imageInfo(try #require(AssetStore(directory: folder).data(for: .image(assetID: id))))
        #expect(info[kCGImagePropertyPixelWidth] as? Int == 40 && info[kCGImagePropertyHasAlpha] as? Bool == true)
    }

    @Test func untrustedNamesAndDataStayOutOfTheDisk() throws {
        let folder = temporaryFolder(), store = AssetStore(directory: folder.appending(path: "imagens"))
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = makeImage(width: 16, height: 16, type: .png)
        for id in ["../../fora", String(repeating: "a", count: 64), String(repeating: "A", count: 64), ""] {
            #expect(throws: AssetError.damaged) { try store.save(image, for: .image(assetID: id)) }
            #expect(store.data(for: .image(assetID: id)) == nil)
        }
        #expect(throws: AssetError.damaged) { try store.save(Data("não é imagem".utf8), for: .appIcon(bundleID: "a")) }
        #expect(throws: AssetError.damaged) { try store.save(makeImage(width: 2_000, height: 10, type: .png), for: .appIcon(bundleID: "a")) }
        #expect(throws: AssetError.notAnImage) { try store.store(imageData: Data("texto".utf8)) }
        try store.save(image, for: .appIcon(bundleID: "../../../fora"))
        #expect(store.data(for: .appIcon(bundleID: "../../../fora")) == image)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["imagens"])
    }

    @MainActor @Test func openingCleansOnlyUnusedImages() throws {
        let folder = temporaryFolder(), assets = AssetStore(directory: folder.appending(path: "imagens"))
        defer { try? FileManager.default.removeItem(at: folder) }
        let used = try assets.store(imageData: makeImage(width: 10, height: 10, type: .png)), unused = try assets.store(imageData: makeImage(width: 11, height: 10, type: .png))
        let store = DeckStore(directory: folder, device: uuid(200), assets: assets)
        var tile = makeTile(10, page: 1, 0, 0)
        tile.content = .widget(WidgetTile(kind: .photo, options: [WidgetOption.photos: used]))
        store.upsert(makePage(1)); store.upsert(tile); store.saveNow()
        _ = DeckStore(directory: folder, device: uuid(200), assets: assets)
        #expect(assets.data(for: .image(assetID: used)) != nil && assets.data(for: .image(assetID: unused)) == nil)
    }
}
