#if os(macOS)
import Foundation
import PainelModel

/// Leitores com dicionário de scripting público.
enum Player: String, Sendable, CaseIterable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var permission: PermissionKind { self == .music ? .automationMusic : .automationSpotify }
    var notification: Notification.Name { .init(self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged") }

    func event(_ command: MediaCommand) -> ScriptEvent {
        let id = switch command { case .playPause: "PlPs"; case .next: "Next"; case .previous: "Prev" }
        return ScriptEvent(target: rawValue, code: (self == .music ? "hook" : "spfy") + id)
    }

    func position(using sender: any ScriptSending) async -> Double? {
        try? await sender.send(.get(.property("pPos", of: .application), from: rawValue), timeout: 5).number
    }

    /// `nil` se não houver faixa ou se a leitura falhar.
    func nowPlaying(using sender: any ScriptSending) async -> NowPlaying? {
        func get(_ object: ScriptObject) async throws -> ScriptReply { try await sender.send(.get(object, from: rawValue), timeout: 5) }
        let track = ScriptObject.property("pTrk", of: .application)
        guard let state = try? await get(.property("pPlS", of: .application)), state != .code("kPSS"),
              let title = try? await get(.property("pnam", of: track)).text else { return nil }
        let duration = try? await get(.property("pDur", of: track)).number
        return NowPlaying(title: title.trimmedForDisplay, artist: (try? await get(.property("pArt", of: track)).text)?.trimmedForDisplay ?? "",
                          duration: duration.map { self == .spotify ? $0 / 1000 : $0 }, position: await position(using: sender),
                          isPlaying: state == .code("kPSP"), playerBundleID: rawValue)
    }
}

/// O que um leitor anuncia ao mudar de faixa ou de estado. Qualquer app pode publicar estes avisos: trata-se como dado não fiável.
struct PlayerNotice: Sendable, Equatable {
    var player: Player
    /// `nil` = parado.
    var track: NowPlaying?

    init(player: Player, track: NowPlaying?) { self.player = player; self.track = track }

    init?(player: Player, info: [AnyHashable: Any]?) {
        guard let info, let state = info["Player State"] as? String else { return nil }
        self.player = player
        guard state != "Stopped", let title = info["Name"] as? String, !title.isEmpty else { track = nil; return }
        func seconds(_ key: String, scale: Double) -> Double? {
            guard let n = (info[key] as? NSNumber)?.doubleValue, n.isFinite, n >= 0 else { return nil }
            return n / scale
        }
        track = NowPlaying(title: title.trimmedForDisplay, artist: (info["Artist"] as? String ?? "").trimmedForDisplay,
                           duration: seconds(player == .music ? "Total Time" : "Duration", scale: 1000),
                           position: seconds("Playback Position", scale: 1),
                           isPlaying: state == "Playing", playerBundleID: player.rawValue)
    }
}

private extension String {
    var trimmedForDisplay: String { String(prefix(300)) }
}
#endif
