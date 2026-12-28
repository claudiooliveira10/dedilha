#if os(macOS)
import Foundation
import Network
import PainelModel

/// Recebe da extensão do navegador o que está a tocar e devolve-lhe os comandos. Só aceita ligações deste Mac feitas pela extensão:
/// o navegador põe a origem em cada ligação, e uma página não a pode falsificar.
@MainActor public final class BrowserBridge {
    public static let port: NWEndpoint.Port = 47615
    nonisolated static let origin = "chrome-extension://npmpkmdoknjbjaldpmgefmojpndonkol"

    /// A faixa do navegador que falou por último; `nil` quando nada toca ou a ligação acaba.
    public var onTrack: (NowPlaying?) -> Void = { _ in }

    private let port: NWEndpoint.Port
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    /// As que já mandaram uma mensagem válida.
    private var known: Set<ObjectIdentifier> = []
    private var active: ObjectIdentifier?
    private static let maxConnections = 4

    public init(port: NWEndpoint.Port = BrowserBridge.port) { self.port = port }

    var actualPort: NWEndpoint.Port? { listener?.port }
    var connectionCount: Int { connections.count }

    public func start() {
        guard listener == nil else { return }
        let socket = NWProtocolWebSocket.Options()
        socket.autoReplyPing = true
        socket.maximumMessageSize = 16_384
        socket.setClientRequestHandler(.main) { _, headers in
            let isOurs = headers.contains { $0.name.lowercased() == "origin" && $0.value == Self.origin }
            return .init(status: isOurs ? .accept : .reject, subprotocol: nil)
        }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        parameters.allowLocalEndpointReuse = true
        parameters.defaultProtocolStack.applicationProtocols.insert(socket, at: 0)
        guard let listener = try? NWListener(using: parameters) else { return }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in MainActor.assumeIsolated { self?.accept(connection) } }
        // Porta ocupada por outra app: o resto da Dedilha funciona na mesma.
        listener.stateUpdateHandler = { [weak self] state in MainActor.assumeIsolated { if case .failed = state { self?.stop() } } }
        listener.start(queue: .main)
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        for connection in connections.values { connection.cancel() }
        connections = [:]
        known = []
        if active != nil { active = nil; onTrack(nil) }
    }

    /// Falso se nenhum navegador estiver a tocar.
    public func send(_ command: MediaCommand) -> Bool {
        guard let active, let connection = connections[active] else { return false }
        let name = switch command { case .playPause: "playPause"; case .next: "next"; case .previous: "previous" }
        let context = NWConnection.ContentContext(identifier: name, metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        connection.send(content: Data(name.utf8), contentContext: context, completion: .idempotent)
        return true
    }

    private func accept(_ connection: NWConnection) {
        guard connections.count < Self.maxConnections else { return connection.cancel() }
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed, .cancelled: self?.close(id)
                default: break
                }
            }
        }
        connection.start(queue: .main)
        receive(connection, id)
        // Uma ligação recusada, ou que nunca se apresenta, não fica a ocupar lugar.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if let self, connections[id] === connection, !known.contains(id) { close(id) }
        }
    }

    private func receive(_ connection: NWConnection, _ id: ObjectIdentifier) {
        connection.receiveMessage { [weak self] data, context, _, error in
            MainActor.assumeIsolated {
                guard let self, self.connections[id] != nil else { return }
                let kind = (context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata)?.opcode
                guard error == nil, kind != .close, context != nil else { return self.close(id) }
                if kind == .text, let data, let message = try? JSONDecoder().decode(Message.self, from: data) { self.read(message, from: id) }
                self.receive(connection, id)
            }
        }
    }

    private func read(_ message: Message, from id: ObjectIdentifier) {
        known.insert(id)
        if let track = message.nowPlaying {
            active = id
            onTrack(track)
        } else if active == id {
            active = nil
            onTrack(nil)
        }
    }

    private func close(_ id: ObjectIdentifier) {
        connections.removeValue(forKey: id)?.forceCancel()
        known.remove(id)
        if active == id { active = nil; onTrack(nil) }
    }

    /// Dados escritos por páginas da internet: tudo é limitado antes de se mostrar.
    struct Message: Decodable {
        struct Track: Decodable { var title: String, artist: String, isPlaying: Bool, duration: Double?, position: Double? }
        var browser: String
        var track: Track?

        var nowPlaying: NowPlaying? {
            guard let track, !track.title.isEmpty else { return nil }
            func seconds(_ n: Double?) -> Double? { n.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
            let bundleID = switch browser { case "Google Chrome": "com.google.Chrome"; case "Microsoft Edge": "com.microsoft.edgemac"; case "Brave": "com.brave.Browser"; default: "org.chromium.Chromium" }
            return NowPlaying(title: String(track.title.prefix(300)), artist: String(track.artist.prefix(300)), duration: seconds(track.duration),
                              position: seconds(track.position), isPlaying: track.isPlaying, playerBundleID: bundleID)
        }
    }
}
#endif
