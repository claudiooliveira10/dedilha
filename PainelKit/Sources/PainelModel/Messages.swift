import Foundation

/// Mensagens entre aparelhos já emparelhados. O emparelhamento tem mensagens próprias em PainelLink.
public enum LinkMessage: Codable, Sendable {
    /// Primeira mensagem do Mac; só depois dela o iPad mostra "ligado".
    case welcome(PeerInfo)
    case hello(PeerInfo)
    /// Documento completo, trocado ao ligar; cada lado junta com o seu.
    case deck(Deck)
    /// Só as entidades alteradas desde o último envio.
    case change(DeckChange)
    /// Nunca repetir após religar.
    case perform(requestID: UUID, action: DeckAction)
    case outcome(requestID: UUID, ActionOutcome)
    case macState(MacState)
    case requestCatalog
    case catalog(apps: [MacApp], shortcuts: [String])
    case requestAsset(AssetKey)
    case asset(AssetKey, Data?)
    case ping(UInt64)
    case pong(UInt64)
}

public enum AssetKey: Codable, Sendable, Hashable {
    case appIcon(bundleID: String)
    case image(assetID: String)
}

public struct PeerInfo: Codable, Sendable, Hashable {
    public static let currentProtocol = 1
    public var device: DeviceID
    public var name: String
    public var protocolVersion: Int
    public init(device: DeviceID, name: String, protocolVersion: Int = PeerInfo.currentProtocol) {
        self.device = device; self.name = name; self.protocolVersion = protocolVersion
    }
}

public struct DeckChange: Codable, Sendable, Hashable {
    public var pages: [Page] = []
    public var tiles: [Tile] = []
    public var customThemes: [CustomTheme] = []
    public var appearance: Appearance?
    public var tombstones: [UUID: Stamp] = [:]
    public init() {}
    public var isEmpty: Bool { pages.isEmpty && tiles.isEmpty && customThemes.isEmpty && appearance == nil && tombstones.isEmpty }
}
