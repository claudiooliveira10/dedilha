import Foundation

/// O que uma tecla faz. Só ações possíveis na Mac App Store: sem simulação de teclado.
public indirect enum DeckAction: Codable, Sendable, Hashable {
    case none
    case openApp(bundleID: String, name: String)
    case openURL(String)
    /// Abre uma app do próprio iPad pelo endereço dela ("youtube://"). No Mac não faz nada.
    case openOnPad(address: String, name: String)
    /// Atalho da app Atalhos, com texto de entrada opcional.
    case runShortcut(name: String, input: String?)
    case media(MediaCommand)
    case volume(VolumeCommand)
    case toggleMicMute
    /// Copia para a área de transferência do Mac.
    case copyText(String)
    case toggleKeepAwake
    case openScreenshotTool
    case startScreenSaver
    case openPage(UUID)
    case goBack
    case sequence([ActionStep])

    /// Verdadeiro se o próprio aparelho a resolve, sem o Mac.
    public var isLocal: Bool {
        switch self { case .none, .openPage, .goBack, .openOnPad: true; default: false }
    }
}

public struct ActionStep: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var action: DeckAction
    public var delayAfter: Double
    public init(id: UUID = UUID(), action: DeckAction, delayAfter: Double = 0) { self.id = id; self.action = action; self.delayAfter = delayAfter }
}

public enum MediaCommand: String, Codable, Sendable, CaseIterable { case playPause, next, previous }

public enum VolumeCommand: Codable, Sendable, Hashable {
    case up, down, toggleMute
    case set(Double) // 0...1
}

public enum ActionOutcome: Codable, Sendable, Hashable {
    case done
    case running
    case needsPermission(PermissionKind)
    case failed(ActionFailure)
}

public enum PermissionKind: String, Codable, Sendable { case automationShortcuts, automationMusic, automationSpotify }

public enum ActionFailure: String, Codable, Sendable, Error {
    case notConnected, appNotFound, invalidURL, shortcutNotFound, noPlayer, unsupportedDevice, timedOut, unknown
    /// Quem está no Mac disse que não.
    case cancelled
}

// MARK: Estado do Mac

public struct MacState: Codable, Sendable, Hashable {
    public var volume: Double?
    public var isMuted: Bool?
    public var isMicMuted: Bool?
    public var keepsAwake = false
    public var frontAppBundleID: String?
    public var frontAppName: String?
    public var nowPlaying: NowPlaying?
    public var stats: SystemStats?
    /// `nil` enquanto ninguém o ligar no Mac.
    public var aiUsage: [AIUsage]?
    public init() {}
}

public struct NowPlaying: Codable, Sendable, Hashable {
    public var title: String, artist: String
    public var duration: Double?, position: Double?
    public var isPlaying: Bool
    public var playerBundleID: String
    public init(title: String, artist: String, duration: Double? = nil, position: Double? = nil, isPlaying: Bool, playerBundleID: String) {
        self.title = title; self.artist = artist; self.duration = duration; self.position = position
        self.isPlaying = isPlaying; self.playerBundleID = playerBundleID
    }
}

public struct SystemStats: Codable, Sendable, Hashable {
    public var cpu: Double // 0...1
    public var memoryUsed: UInt64, memoryTotal: UInt64
    public var bytesInPerSecond: Double, bytesOutPerSecond: Double
    public var batteryLevel: Double?, isCharging: Bool?
    public init(cpu: Double, memoryUsed: UInt64, memoryTotal: UInt64, bytesInPerSecond: Double, bytesOutPerSecond: Double, batteryLevel: Double? = nil, isCharging: Bool? = nil) {
        self.cpu = cpu; self.memoryUsed = memoryUsed; self.memoryTotal = memoryTotal
        self.bytesInPerSecond = bytesInPerSecond; self.bytesOutPerSecond = bytesOutPerSecond
        self.batteryLevel = batteryLevel; self.isCharging = isCharging
    }
}

public struct MacApp: Codable, Sendable, Hashable, Identifiable {
    public var id: String { bundleID }
    public var bundleID: String, name: String
    public init(bundleID: String, name: String) { self.bundleID = bundleID; self.name = name }
}
