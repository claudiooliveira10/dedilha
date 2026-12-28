import CryptoKit
import Foundation
import Network
import OSLog
import PainelModel
import Security

enum CloseReason: Equatable {
    /// Fechada por este lado.
    case local
    case localNetworkDenied
    /// O outro aparelho não tem a chave esperada.
    case wrongPeer
    /// O outro aparelho não conhece a nossa chave.
    case rejectedByPeer
    case refused(Refusal)
    case protocolViolation
    case timedOut
    case network(String)
}

/// Uma ligação TLS com tramas. Só entrega `LinkMessage` quando `isAuthorised`.
@MainActor final class LinkChannel {
    var isAuthorised = false
    var onReady: () -> Void = {}
    var onPairing: (PairMessage) -> Void = { _ in }
    var onMessage: (LinkMessage) -> Void = { _ in }
    var onLocalNetworkDenied: () -> Void = {}
    var onClose: (CloseReason) -> Void = { _ in }

    /// O TLS acabou. `peer` e `exporter` são válidos a partir daqui.
    private(set) var isReady = false
    private(set) var peer: Fingerprint = Data()
    private(set) var exporter = Data()

    private let connection: NWConnection
    private var reader = FrameReader()
    private var incomingBulk = Data()
    private var outgoingBulk: [Data] = []
    private var isSendingBulk = false
    private var isSendingState = false
    private var pendingState: LinkMessage?
    private var isClosed = false
    private var isRefusing = false
    private var refusedPeerKey = false
    /// O outro lado apresentou a chave esperada: só esse pode dizer que não nos conhece.
    private var acceptedPeerKey = false
    private var lastReceived = ContinuousClock.now
    private let deadline = Delayed()
    private let heartbeat = Delayed()

    init(_ connection: NWConnection) { self.connection = connection }

    var remoteHost: NWEndpoint.Host? { if case .hostPort(let host, _) = connection.endpoint { host } else { nil } }

    /// `accepts` decide pela chave apresentada; é a única decisão de confiança do TLS.
    static func parameters(identity: LocalIdentity, accepts: @escaping @MainActor (Fingerprint) -> Bool) throws -> NWParameters {
        guard let local = sec_identity_create(identity.identity) else { throw IdentityError.unusable }
        let tls = NWProtocolTLS.Options(), options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_local_identity(options, local)
        sec_protocol_options_set_peer_authentication_required(options, true)
        sec_protocol_options_set_tls_resumption_enabled(options, false)
        sec_protocol_options_set_verify_block(options, { _, trust, complete in
            let chain = SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue()) as? [SecCertificate]
            guard let fingerprint = chain?.first.flatMap(fingerprint(of:)) else { return complete(false) }
            complete(MainActor.assumeIsolated { accepts(fingerprint) })
        }, .main)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 10
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        return NWParameters(tls: tls, tcp: tcp)
    }

    static func client(to endpoint: NWEndpoint, identity: LocalIdentity, accepts: @escaping @MainActor (Fingerprint) -> Bool) throws -> LinkChannel {
        weak var channel: LinkChannel?
        let parameters = try parameters(identity: identity) { fingerprint in
            let ok = accepts(fingerprint)
            channel?.acceptedPeerKey = ok
            if !ok, let channel {
                channel.refusedPeerKey = true
                // Com Bonjour, a ligação recusada pode ficar a preparar-se sem nunca falhar: fecha-se aqui, já depois de o TLS responder.
                Task { channel.close(.wrongPeer) }
            }
            return ok
        }
        let created = LinkChannel(NWConnection(to: endpoint, using: parameters))
        channel = created
        return created
    }

    func start(deadline limit: Duration) {
        connection.stateUpdateHandler = { [weak self] state in MainActor.assumeIsolated { self?.changed(state) } }
        setDeadline(limit)
        connection.start(queue: .main)
    }

    /// Fecha se a etapa seguinte demorar; `nil` retira o prazo.
    func setDeadline(_ limit: Duration?) {
        guard let limit else { return deadline.cancel() }
        deadline.schedule(limit) { [weak self] in self?.close(.timedOut) }
    }

    func close(_ reason: CloseReason = .local) {
        guard !isClosed else { return }
        isClosed = true
        deadline.cancel(); heartbeat.cancel()
        connection.stateUpdateHandler = nil
        connection.cancel()
        onClose(reason)
    }

    /// Diz o motivo ao outro lado e só depois fecha.
    func refuse(_ refusal: Refusal) {
        guard !isClosed else { return }
        isAuthorised = false
        heartbeat.cancel()
        send(.refused(refusal))
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
        isRefusing = true
        // O outro lado fecha ao ler o motivo; se não fechar, fecha este.
        deadline.schedule(.seconds(1)) { [weak self] in self?.close() }
    }

    // MARK: Envio

    func send(_ message: PairMessage) {
        guard let body = try? JSONEncoder().encode(message) else { return }
        write(Frame(kind: .pairing, body: body))
    }

    func send(_ message: LinkMessage) {
        guard isAuthorised, !isClosed else { return }
        switch message {
        case .deck, .asset:
            // Podem ser grandes: codificar fora do ecrã principal.
            Task { @MainActor [weak self] in
                let body = await Task.detached { try? JSONEncoder().encode(message) }.value
                self?.sendBody(body, for: message)
            }
        case .macState where isSendingState:
            pendingState = message
        default:
            sendBody(try? JSONEncoder().encode(message), for: message)
        }
    }

    private func sendBody(_ body: Data?, for message: LinkMessage) {
        guard let body, body.count <= Frame.maxBulk else {
            linkLog.error("Message not sent: too large or not encodable")
            if case .asset(let key, .some) = message { send(.asset(key, nil)) }
            return
        }
        if body.count > Frame.maxBody {
            outgoingBulk.append(body)
            sendNextBulkPart()
        } else if case .macState = message {
            // Só interessa o estado mais recente: espera que o anterior saia.
            isSendingState = true
            write(Frame(kind: .message, body: body)) { [weak self] in
                guard let self else { return }
                isSendingState = false
                if let next = pendingState { pendingState = nil; send(next) }
            }
        } else {
            write(Frame(kind: .message, body: body))
        }
    }

    /// Um bloco de cada vez, para os toques passarem entre blocos.
    private func sendNextBulkPart() {
        guard !isSendingBulk, let body = outgoingBulk.first else { return }
        let part = Data(body.prefix(Frame.maxBody)), rest = Data(body.dropFirst(Frame.maxBody))
        if rest.isEmpty { outgoingBulk.removeFirst() } else { outgoingBulk[0] = rest }
        isSendingBulk = true
        write(Frame(kind: rest.isEmpty ? .bulkEnd : .bulkPart, body: part)) { [weak self] in
            self?.isSendingBulk = false
            self?.sendNextBulkPart()
        }
    }

    private func write(_ frame: Frame, then done: @escaping @MainActor () -> Void = {}) {
        guard !isClosed else { return }
        connection.send(content: frame.encoded, completion: .contentProcessed { error in
            // Um erro de envio chega também pela leitura, que fecha a ligação com o motivo certo.
            if error == nil { MainActor.assumeIsolated(done) }
        })
    }

    // MARK: Receção

    private func changed(_ state: NWConnection.State) {
        switch state {
        case .ready:
            guard readSession() else { return close(.protocolViolation) }
            isReady = true
            lastReceived = .now
            onReady()
            receive()
        case .waiting(let error):
            // Recusa de rede local: esperar, porque o utilizador pode estar a responder ao pedido.
            if isLocalNetworkDenied(error) || connection.currentPath?.unsatisfiedReason == .localNetworkDenied { onLocalNetworkDenied() }
            else { close(reason(for: error)) }
        case .failed(let error): close(reason(for: error))
        case .cancelled: close(.network(String(localized: "The connection was closed.", bundle: .module)))
        default: break
        }
    }

    private func readSession() -> Bool {
        guard let metadata = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else { return false }
        let session = metadata.securityProtocolMetadata
        var certificate: SecCertificate?
        sec_protocol_metadata_access_peer_certificate_chain(session) { item in
            if certificate == nil { certificate = sec_certificate_copy_ref(item).takeRetainedValue() }
        }
        let label = "EXPORTER-Channel-Binding"
        guard let peer = certificate.flatMap(fingerprint(of:)),
              let secret = label.withCString({ sec_protocol_metadata_create_secret(session, label.utf8.count, $0, 32) }) else { return false }
        self.peer = peer
        exporter = Data(secret as DispatchData)
        return exporter.count == 32
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Frame.maxBody + Frame.headerSize) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated { self?.received(data, isComplete: isComplete, error: error) }
        }
    }

    private func received(_ data: Data?, isComplete: Bool, error: NWError?) {
        guard !isClosed else { return }
        if let data, !isRefusing {
            lastReceived = .now
            reader.append(data)
            do {
                while !isClosed, !isRefusing, let frame = try reader.next(limit: isAuthorised ? Frame.maxBody : Frame.maxUnauthorised) { try handle(frame) }
            } catch {
                linkLog.error("Connection closed: \(String(describing: error), privacy: .public)")
                return close(.protocolViolation)
            }
        }
        if let error { close(reason(for: error)) }
        else if isComplete { close(.network(String(localized: "The connection was closed.", bundle: .module))) }
        else if !isClosed { receive() }
    }

    private func handle(_ frame: Frame) throws {
        if frame.kind == .pairing {
            let message = try JSONDecoder().decode(PairMessage.self, from: frame.body)
            if case .refused(let refusal) = message { close(.refused(refusal)) } else { onPairing(message) }
            return
        }
        guard isAuthorised else { throw ChannelError.notAuthorised }
        switch frame.kind {
        case .bulkPart, .bulkEnd:
            guard incomingBulk.count + frame.body.count <= Frame.maxBulk else { throw FrameError.tooLarge }
            incomingBulk.append(frame.body)
            guard frame.kind == .bulkEnd else { return }
            let body = incomingBulk
            incomingBulk = Data()
            Task { @MainActor [weak self] in
                let message = await Task.detached { try? JSONDecoder().decode(LinkMessage.self, from: body) }.value
                self?.deliver(message)
            }
        default: deliver(try? JSONDecoder().decode(LinkMessage.self, from: frame.body))
        }
    }

    private func deliver(_ message: LinkMessage?) {
        guard isAuthorised, !isClosed else { return }
        switch message {
        case nil: linkLog.error("Ignored a message this version does not understand")
        case .ping(let n): send(.pong(n))
        case .pong: break
        case let message?: onMessage(message)
        }
    }

    // MARK: Sinal de vida

    /// Fecha se não chegar nada durante `silence`. Só o iPad envia `ping`.
    func startHeartbeat(_ environment: LinkEnvironment, sendsPings: Bool, count: UInt64 = 0) {
        heartbeat.schedule(environment.pingEvery) { [weak self] in
            guard let self else { return }
            guard ContinuousClock.now - lastReceived < environment.silence else { return close(.timedOut) }
            if sendsPings { send(.ping(count)) }
            startHeartbeat(environment, sendsPings: sendsPings, count: count + 1)
        }
    }

    private func reason(for error: NWError) -> CloseReason {
        if refusedPeerKey { return .wrongPeer }
        if isLocalNetworkDenied(error) { return .localNetworkDenied }
        if case .tls(let status) = error, acceptedPeerKey, Self.rejectedKeyAlerts.contains(status) { return .rejectedByPeer }
        return .network(error.localizedDescription)
    }

    /// Alertas com que o outro lado recusa o nosso certificado.
    private static let rejectedKeyAlerts: Set<OSStatus> = [errSSLPeerBadCert, errSSLPeerUnsupportedCert, errSSLPeerCertRevoked,
        errSSLPeerCertExpired, errSSLPeerCertUnknown, errSSLPeerUnknownCA, errSSLPeerAccessDenied]
}

enum ChannelError: Error { case notAuthorised }

let linkLog = Logger(subsystem: "pt.cooptec.painel", category: "link")

func isLocalNetworkDenied(_ error: NWError) -> Bool {
    if case .dns(let code) = error { return code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) }
    return false
}

private func fingerprint(of certificate: SecCertificate) -> Fingerprint? {
    guard let key = SecCertificateCopyKey(certificate), let data = SecKeyCopyExternalRepresentation(key, nil) as Data? else { return nil }
    return DeviceIdentityStore.fingerprint(ofPublicKey: data)
}
