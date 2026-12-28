import Foundation

public typealias DeviceID = UUID

/// Relógio lógico (Lamport): ganha o contador maior; em empate, o maior `device`.
public struct Stamp: Codable, Sendable, Hashable, Comparable {
    public var counter: UInt64
    public var device: DeviceID
    public init(counter: UInt64, device: DeviceID) { self.counter = counter; self.device = device }
    public static func < (a: Stamp, b: Stamp) -> Bool {
        a.counter != b.counter ? a.counter < b.counter : a.device.uuidString < b.device.uuidString
    }
}

/// Documento partilhado pelo Mac e pelo iPad. Cada entidade tem o seu `stamp`, para juntar edições sem perder trabalho.
public struct Deck: Codable, Sendable, Hashable {
    public static let currentSchema = 1
    public var schema = Deck.currentSchema
    public var pages: [Page]
    public var tiles: [Tile]
    public var customThemes: [CustomTheme]
    public var appearance: Appearance
    /// Entidades apagadas: id -> momento em que foram apagadas.
    public var tombstones: [UUID: Stamp]

    public init(pages: [Page], tiles: [Tile], customThemes: [CustomTheme] = [], appearance: Appearance, tombstones: [UUID: Stamp] = [:]) {
        self.pages = pages; self.tiles = tiles; self.customThemes = customThemes
        self.appearance = appearance; self.tombstones = tombstones
    }
}

public struct Page: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var icon: TileIcon
    /// Página que contém esta; `nil` = primeiro nível.
    public var parentID: UUID?
    public var order: Double
    public var columns: Int
    public var rows: Int
    /// Mostra esta página quando uma destas apps fica ativa no Mac.
    public var autoShowBundleIDs: [String]
    public var stamp: Stamp
    public init(id: UUID = UUID(), name: String, icon: TileIcon, parentID: UUID? = nil, order: Double, columns: Int = 6, rows: Int = 4, autoShowBundleIDs: [String] = [], stamp: Stamp) {
        self.id = id; self.name = name; self.icon = icon; self.parentID = parentID; self.order = order
        self.columns = columns; self.rows = rows; self.autoShowBundleIDs = autoShowBundleIDs; self.stamp = stamp
    }
}

public struct GridFrame: Codable, Sendable, Hashable {
    public var column: Int, row: Int, width: Int, height: Int
    public init(column: Int, row: Int, width: Int = 1, height: Int = 1) {
        self.column = column; self.row = row; self.width = width; self.height = height
    }
    public func intersects(_ o: GridFrame) -> Bool {
        column < o.column + o.width && o.column < column + width && row < o.row + o.height && o.row < row + height
    }
}

public struct Tile: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var pageID: UUID
    public var frame: GridFrame
    public var content: TileContent
    /// Última alteração do conteúdo.
    public var stamp: Stamp
    /// Última mudança de lugar (`pageID` e `frame`), à parte para mover num aparelho não apagar o que se escreveu no outro.
    public var placeStamp: Stamp
    public init(id: UUID = UUID(), pageID: UUID, frame: GridFrame, content: TileContent, stamp: Stamp, placeStamp: Stamp? = nil) {
        self.id = id; self.pageID = pageID; self.frame = frame; self.content = content; self.stamp = stamp
        self.placeStamp = placeStamp ?? stamp
    }

    /// Os painéis gravados antes de haver `placeStamp` só têm `stamp`, que valia para tudo.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(UUID.self, forKey: .id), pageID: try values.decode(UUID.self, forKey: .pageID),
            frame: try values.decode(GridFrame.self, forKey: .frame), content: try values.decode(TileContent.self, forKey: .content),
            stamp: try values.decode(Stamp.self, forKey: .stamp), placeStamp: try values.decodeIfPresent(Stamp.self, forKey: .placeStamp))
    }
}

public enum TileContent: Codable, Sendable, Hashable {
    case key(KeyTile)
    case widget(WidgetTile)
}

public struct KeyTile: Codable, Sendable, Hashable {
    public var title: String
    public var showsTitle: Bool
    public var icon: TileIcon
    /// Cor própria "#RRGGBB"; `nil` = cor do tema.
    public var tint: String?
    public var action: DeckAction
    public init(title: String, showsTitle: Bool = true, icon: TileIcon, tint: String? = nil, action: DeckAction) {
        self.title = title; self.showsTitle = showsTitle; self.icon = icon; self.tint = tint; self.action = action
    }
}

public enum TileIcon: Codable, Sendable, Hashable {
    case symbol(String)
    case emoji(String)
    case app(bundleID: String)
    /// Imagem do utilizador; o identificador é o SHA-256 (hex) dos dados.
    case image(assetID: String)
}

public enum WidgetKind: String, Codable, Sendable, CaseIterable {
    case clock, worldClock, date, weather, timer, stopwatch, pomodoro, nowPlaying, volume, micLevelMute
    case cpu, memory, network, battery, frontApp, note, photo, agenda, reminders, aiUsage
}

public struct WidgetTile: Codable, Sendable, Hashable {
    public var kind: WidgetKind
    /// Variante visual do widget; 0 = a do tema.
    public var variant: Int
    /// Opções próprias de cada widget (cidade, fuso, minutos, texto...). As chaves estão em `WidgetOption`.
    public var options: [String: String]
    public var tint: String?
    public init(kind: WidgetKind, variant: Int = 0, options: [String: String] = [:], tint: String? = nil) {
        self.kind = kind; self.variant = variant; self.options = options; self.tint = tint
    }
}

public enum WidgetOption {
    public static let title = "title", timeZone = "timeZone", minutes = "minutes", breakMinutes = "breakMinutes"
    public static let city = "city", latitude = "latitude", longitude = "longitude", text = "text"
    /// Lista de assetID separados por vírgulas.
    public static let photos = "photos", uses24h = "uses24h", showsSeconds = "showsSeconds"
}

// MARK: Aspeto

public struct Appearance: Codable, Sendable, Hashable {
    /// Quando verdadeiro, o Mac usa a seleção do iPad e as alterações aplicam-se aos dois.
    public var linked: Bool
    public var pad: ThemeSelection
    public var mac: ThemeSelection
    public var stamp: Stamp
    public init(linked: Bool = true, pad: ThemeSelection, mac: ThemeSelection, stamp: Stamp) {
        self.linked = linked; self.pad = pad; self.mac = mac; self.stamp = stamp
    }
}

public struct ThemeSelection: Codable, Sendable, Hashable {
    /// Id de um tema incluído ou `CustomTheme.id.uuidString`.
    public var themeID: String
    /// Troca para o tema parceiro quando o aspeto do sistema é o oposto.
    public var followsSystem: Bool
    public var overrides: ThemeOverrides
    public init(themeID: String, followsSystem: Bool = false, overrides: ThemeOverrides = .init()) {
        self.themeID = themeID; self.followsSystem = followsSystem; self.overrides = overrides
    }
}

public struct ThemeOverrides: Codable, Sendable, Hashable {
    public var accent: String?
    public var shape: KeyShape?
    public var type: TypeStyle?
    public var motion: PressMotion?
    public var sound: KeySound?
    public var soundEnabled = false
    public var hapticsEnabled = true
    /// Espaço entre teclas, 0.5...2 (1 = o do tema).
    public var spacing = 1.0
    public init() {}
}

public struct CustomTheme: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var theme: Theme
    public var stamp: Stamp
    public init(id: UUID = UUID(), theme: Theme, stamp: Stamp) { self.id = id; self.theme = theme; self.stamp = stamp }
}
