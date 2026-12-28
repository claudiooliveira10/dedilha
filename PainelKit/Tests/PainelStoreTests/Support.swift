import CoreGraphics
import Foundation
import ImageIO
import PainelModel
import UniformTypeIdentifiers
@testable import PainelStore

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func uuid(_ n: Int) -> UUID { UUID(uuid: (9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(n >> 8), UInt8(n & 255))) }

let origin = Stamp(counter: 0, device: uuid(0))

func keyContent(_ title: String, _ action: DeckAction = .none) -> TileContent {
    .key(KeyTile(title: title, icon: .symbol("star"), action: action))
}

func makeTile(_ id: Int, page: Int = 1, _ column: Int, _ row: Int, _ width: Int = 1, _ height: Int = 1, title: String = "") -> Tile {
    Tile(id: uuid(id), pageID: uuid(page), frame: GridFrame(column: column, row: row, width: width, height: height), content: keyContent(title), stamp: origin)
}

func makePage(_ id: Int, parent: Int? = nil, columns: Int = 4, rows: Int = 3) -> Page {
    Page(id: uuid(id), name: "P\(id)", icon: .symbol("star"), parentID: parent.map(uuid), order: Double(id), columns: columns, rows: rows, stamp: origin)
}

func makeDeck(_ pages: [Page], _ tiles: [Tile] = []) -> Deck {
    let theme = ThemeSelection(themeID: "nevoeiro")
    return Deck(pages: pages, tiles: tiles, appearance: Appearance(pad: theme, mac: theme, stamp: origin)).normalized
}

/// Tal como gravado antes de as teclas terem `placeStamp`.
func inOldFormat(_ deck: Deck) throws -> Deck {
    var file = try JSONSerialization.jsonObject(with: JSONEncoder().encode(deck)) as! [String: Any]
    file["tiles"] = (file["tiles"] as! [[String: Any]]).map { $0.filter { $0.key != "placeStamp" } }
    return try JSONDecoder().decode(Deck.self, from: JSONSerialization.data(withJSONObject: file))
}

@MainActor func makeStore(_ deck: Deck, device: Int = 200) -> DeckStore {
    let store = DeckStore(deck: deck, device: uuid(device), file: nil, assets: nil)
    store.typingPause = .zero
    return store
}

func hasOverlap(_ tiles: [Tile]) -> Bool {
    tiles.indices.contains { i in tiles.indices.contains { $0 > i && tiles[i].frame.intersects(tiles[$0].frame) } }
}

func temporaryFolder() -> URL { FileManager.default.temporaryDirectory.appending(path: "painel-\(UUID().uuidString)") }

func makeImage(width: Int, height: Int, type: UTType, alpha: Bool = false, noise: Bool = false, properties: [CFString: Any] = [:]) -> Data {
    let info: CGImageAlphaInfo = alpha ? .premultipliedLast : .noneSkipLast
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info.rawValue)!
    if noise {
        var generator = SeededGenerator(7)
        let words = context.data!.bindMemory(to: UInt64.self, capacity: width * height / 2)
        for index in 0..<width * height / 2 { words[index] = generator.next() | 0xFF00_0000_FF00_0000 }
    } else {
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.7, alpha: alpha ? 0.5 : 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    let data = NSMutableData(), destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
    CGImageDestinationFinalize(destination)
    return data as Data
}

func imageInfo(_ data: Data) -> [CFString: Any] {
    CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil) as! [CFString: Any]
}
