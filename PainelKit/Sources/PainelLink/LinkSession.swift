import Foundation
import PainelModel

/// Tipo Bonjour; tem de constar em `NSBonjourServices` nas duas apps.
public let linkServiceType = "_painel._tcp"

public enum LinkProblem: Sendable, Equatable {
    case localNetworkDenied, macNotFound, notTrusted, versionMismatch
    case network(String)
}

public enum LinkStatus: Sendable, Equatable {
    case idle
    /// iPad: à procura do Mac. Mac: à espera do iPad.
    case searching
    case connecting(name: String)
    case connected(PeerInfo)
    case problem(LinkProblem)
}

@MainActor public protocol LinkSession: AnyObject {
    var status: LinkStatus { get }
    var trusted: [TrustedPeer] { get }
    /// Envia só se houver ligação; nada fica em fila para depois.
    func send(_ m: LinkMessage)
    /// Mensagens de aparelhos de confiança. Começa cada ligação com `hello` (no Mac) ou `welcome` (no iPad).
    /// O fluxo continua entre ligações; `ping` e `pong` não aparecem.
    func messages() -> AsyncStream<LinkMessage>
    func start()
    func stop()
    func forget(_ id: DeviceID)
}

@MainActor final class MessageHub {
    private var continuations: [UUID: AsyncStream<LinkMessage>.Continuation] = [:]

    func stream() -> AsyncStream<LinkMessage> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: LinkMessage.self)
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in Task { @MainActor in self?.continuations[id] = nil } }
        return stream
    }

    func yield(_ message: LinkMessage) { for c in continuations.values { c.yield(message) } }
}

/// Tempos e rede; os testes encurtam-nos e usam só 127.0.0.1, sem Bonjour.
struct LinkEnvironment {
    var pairingWindow: Duration = .seconds(120)
    var approvalTime: Duration = .seconds(60)
    var handshake: Duration = .seconds(10)
    /// No Mac, para o TLS e para a troca de números: não esperam por ninguém, por isso são curtos.
    var automaticStep: Duration = .seconds(3)
    /// Quanto se espera por um Mac que não responde quando há outro por tentar.
    var patience: Duration = .seconds(1.5)
    var search: Duration = .seconds(10)
    var pingEvery: Duration = .seconds(5)
    var silence: Duration = .seconds(12)
    var backoff: [Duration] = [.milliseconds(250), .milliseconds(500), .seconds(1), .seconds(2), .seconds(5)]
    var loopbackOnly = false

    func retryDelay(after failures: Int) -> Duration {
        backoff[min(max(failures - 1, 0), backoff.count - 1)] * Double.random(in: 0.8...1.2)
    }
}

/// Uma ação adiada que se pode cancelar ou substituir.
@MainActor final class Delayed {
    private var task: Task<Void, Never>?
    func schedule(_ delay: Duration, _ action: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { action() }
        }
    }
    func cancel() { task?.cancel(); task = nil }
    deinit { task?.cancel() }
}
