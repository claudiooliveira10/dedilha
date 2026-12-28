import Foundation
import Network
import Observation
import PainelModel

/// Lado do Mac: anuncia-se na rede local e só aceita iPads emparelhados.
@MainActor @Observable public final class MacHost: LinkSession {
    public private(set) var status = LinkStatus.idle
    public var trusted: [TrustedPeer] { identity.trusted }
    /// Janela de emparelhamento a mostrar no ecrã; `nil` quando está fechada ou terminou bem.
    public private(set) var pairing: HostPairing?

    private struct Candidate {
        let channel: LinkChannel
        let name: String
        var macNonce = Data()
        var padNonce: Data?
        var macApproved = false
        var padConfirmed = false
    }

    private static let maxChannels = 32
    private static let maxUnprovenPerHost = 4

    private let identity: DeviceIdentityStore
    private let name: String
    @ObservationIgnored private let environment: LinkEnvironment
    @ObservationIgnored private let hub = MessageHub()
    @ObservationIgnored private let instance = randomBytes(6).map { String(format: "%02x", $0) }.joined()
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var lifecycle: AppLifecycle?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isSuspended = false
    @ObservationIgnored private var listenerFailures = 0
    @ObservationIgnored private let restart = Delayed()
    @ObservationIgnored private let pairingExpiry = Delayed()
    @ObservationIgnored private var channels: [LinkChannel] = []
    @ObservationIgnored private var connected: [(channel: LinkChannel, peer: PeerInfo)] = []
    @ObservationIgnored private var secret: Data?
    @ObservationIgnored private var candidate: Candidate?
    /// Pediram os algarismos e ainda não trocaram os números: não ocupam o lugar de ninguém.
    @ObservationIgnored private var hopefuls: [Candidate] = []
    /// Pedidos já entregues, para nunca executar o mesmo duas vezes.
    @ObservationIgnored private var seenRequests: [UUID] = []

    public convenience init(identity: DeviceIdentityStore, name: String) {
        self.init(identity: identity, name: name, environment: LinkEnvironment())
    }

    init(identity: DeviceIdentityStore, name: String, environment: LinkEnvironment) {
        self.identity = identity; self.name = displayName(name); self.environment = environment
        // Para a lista aparecer com as ligações desligadas; uma falha aqui volta a surgir, com aviso, ao começar.
        try? identity.loadTrust()
    }

    /// Porta em uso, para os testes sem Bonjour.
    var port: NWEndpoint.Port? { listener?.port }
    var serviceInstance: String { instance }

    public func messages() -> AsyncStream<LinkMessage> { hub.stream() }

    public var hasSeveralPads: Bool { connected.count > 1 }

    /// Envia a todos os iPads ligados.
    public func send(_ m: LinkMessage) { for c in connected { c.channel.send(m) } }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        isSuspended = false
        lifecycle = AppLifecycle(suspend: { [weak self] in self?.suspend() }, resume: { [weak self] in self?.resume() })
        startListener()
    }

    public func stop() {
        isRunning = false
        lifecycle = nil
        endPairing(nil, tellPad: .rejected)
        closeAll()
        status = .idle
    }

    private func suspend() {
        isSuspended = true
        if pairing != nil { endPairing(.connectionLost, tellPad: .expired) }
        closeAll()
    }

    private func resume() {
        isSuspended = false
        // Se o anterior ainda está a fechar, `listenerChanged` recomeça quando terminar.
        if isRunning, listener == nil { startListener() }
    }

    private func closeAll() {
        restart.cancel()
        listener?.cancel()
        for channel in channels { channel.close() }
    }

    public func forget(_ id: DeviceID) {
        let failure: String?
        do { try identity.forget(id); failure = nil } catch { failure = error.localizedDescription }
        for c in connected where c.peer.device == id { c.channel.refuse(.notTrusted); drop(c.channel) }
        // Também os que ainda não disseram olá.
        for channel in channels where channel.isAuthorised && !identity.isTrusted(channel.peer) { channel.close() }
        if let failure { status = .problem(.network(failure)) }
    }

    // MARK: Receber ligações

    private func startListener() {
        guard isRunning, !isSuspended, listener == nil else { return }
        do {
            try identity.loadTrust()
            let parameters = try LinkChannel.parameters(identity: try identity.local()) { [weak self] fingerprint in
                guard let self else { return false }
                return identity.isTrusted(fingerprint) || isPairingOpen
            }
            if environment.loopbackOnly { parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any) }
            let listener = try NWListener(using: parameters)
            listener.stateUpdateHandler = { [weak self] state in MainActor.assumeIsolated { self?.listenerChanged(state) } }
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    guard let self else { return connection.cancel() }
                    self.accept(connection)
                }
            }
            self.listener = listener
            advertise()
            listener.start(queue: .main)
        } catch {
            status = .problem(.network(error.localizedDescription))
            retryListener()
        }
    }

    private func retryListener() {
        listenerFailures += 1
        restart.schedule(environment.retryDelay(after: listenerFailures)) { [weak self] in self?.startListener() }
    }

    private func listenerChanged(_ state: NWListener.State) {
        switch state {
        case .ready:
            listenerFailures = 0
            updateStatus()
        case .waiting(let error):
            status = .problem(isLocalNetworkDenied(error) ? .localNetworkDenied : .network(error.localizedDescription))
        case .failed(let error):
            status = .problem(isLocalNetworkDenied(error) ? .localNetworkDenied : .network(error.localizedDescription))
            listener = nil
            if isRunning, !isSuspended { retryListener() }
        case .cancelled:
            // Só recomeçar depois de o nome anterior sair da rede, para o Bonjour não o mudar.
            listener = nil
            startListener()
        default: break
        }
    }

    /// O nome legível do Mac só se anuncia durante o emparelhamento.
    private func advertise() {
        guard let listener, !environment.loopbackOnly else { return }
        var record = NWTXTRecord()
        if isPairingOpen, let pairing {
            record["n"] = name
            record["m"] = pairing.method == .code ? "code" : "qr"
        }
        listener.service = NWListener.Service(name: instance, type: linkServiceType, txtRecord: record)
    }

    private func updateStatus() {
        guard isRunning else { return }
        status = connected.last.map { .connected($0.peer) } ?? .searching
    }

    private func accept(_ connection: NWConnection) {
        let channel = LinkChannel(connection)
        guard isRunning, makeRoom(for: channel) else { return connection.cancel() }
        channels.append(channel)
        channel.onReady = { [weak self, unowned channel] in
            guard let self else { return }
            channel.isAuthorised = identity.isTrusted(channel.peer)
            channel.setDeadline(environment.handshake)
            if !channel.isAuthorised, !isPairingOpen { channel.refuse(.notTrusted) }
        }
        channel.onPairing = { [weak self, unowned channel] in self?.pair($0, channel) }
        channel.onMessage = { [weak self, unowned channel] in self?.received($0, channel) }
        channel.onClose = { [weak self, unowned channel] _ in
            guard let self else { return }
            channels.removeAll { $0 === channel }
            hopefuls.removeAll { $0.channel === channel }
            drop(channel)
            if candidate?.channel === channel {
                candidate = nil
                endPairing(.connectionLost)
            }
        }
        channel.start(deadline: environment.automaticStep)
    }

    /// Quem ainda não provou quem é nunca tira o lugar a um iPad emparelhado: sai o mais antigo.
    private func makeRoom(for new: LinkChannel) -> Bool {
        let unproven = channels.filter { !$0.isAuthorised && $0 !== candidate?.channel }
        let sameHost = unproven.filter { $0.remoteHost == new.remoteHost }
        if sameHost.count >= Self.maxUnprovenPerHost { sameHost[0].close() }
        else if channels.count >= Self.maxChannels { unproven.first?.close() }
        return channels.count < Self.maxChannels
    }

    private func drop(_ channel: LinkChannel) {
        guard connected.contains(where: { $0.channel === channel }) else { return }
        connected.removeAll { $0.channel === channel }
        updateStatus()
    }

    private func received(_ message: LinkMessage, _ channel: LinkChannel) {
        if case .hello(let info) = message { return greet(info, channel) }
        guard connected.contains(where: { $0.channel === channel }) else { return channel.close(.protocolViolation) }
        switch message {
        case .welcome: return channel.close(.protocolViolation)
        case .perform(let id, _):
            guard !seenRequests.contains(id) else { return }
            seenRequests.append(id)
            if seenRequests.count > 512 { seenRequests.removeFirst() }
        case .change:
            for other in connected where other.channel !== channel { other.channel.send(message) }
        default: break
        }
        hub.yield(message)
    }

    private func greet(_ info: PeerInfo, _ channel: LinkChannel) {
        guard info.device == DeviceIdentityStore.deviceID(for: channel.peer),
              !connected.contains(where: { $0.channel === channel }) else { return channel.close(.protocolViolation) }
        guard info.protocolVersion == PeerInfo.currentProtocol else {
            channel.refuse(.versionMismatch)
            status = .problem(.versionMismatch)
            return
        }
        do {
            let peer = PeerInfo(device: info.device, name: displayName(info.name))
            try identity.trust(channel.peer, name: peer.name)
            let welcome = LinkMessage.welcome(try identity.info(name: name))
            // Do mesmo iPad fica só a ligação mais recente.
            for old in connected where old.peer.device == info.device { old.channel.close() }
            connected.append((channel, peer))
            channel.setDeadline(nil)
            channel.startHeartbeat(environment, sendsPings: false)
            channel.send(welcome)
            updateStatus()
            hub.yield(.hello(peer))
        } catch {
            status = .problem(.network(error.localizedDescription))
            channel.close()
        }
    }

    // MARK: Emparelhar

    private var isPairingOpen: Bool {
        guard let pairing else { return false }
        if case .failed = pairing.step { return false }
        return true
    }

    /// Abre a janela de emparelhamento. O método dos algarismos só vale se for escolhido aqui.
    public func beginPairing(method: PairingMethod = .qr) {
        endPairing(nil, tellPad: .expired)
        start()
        let expires = Date.now + environment.pairingWindow.seconds
        do {
            let fingerprint = try identity.local().fingerprint
            let newSecret = method == .qr ? randomBytes(16) : nil
            secret = newSecret
            pairing = HostPairing(method: method, qr: newSecret.map { QRPayload(instance: instance, fingerprint: fingerprint, secret: $0).text },
                                  expiresAt: expires, step: .waiting)
            pairingExpiry.schedule(environment.pairingWindow) { [weak self] in self?.endPairing(.expired, tellPad: .expired) }
            advertise()
        } catch {
            pairing = HostPairing(method: method, qr: nil, expiresAt: expires, step: .failed(.couldNotSave))
        }
    }

    /// O utilizador permite o iPad ou confirma que os algarismos são iguais.
    public func approve() {
        guard let candidate else { return }
        switch pairing?.step {
        case .askToAllow, .compare: break
        default: return
        }
        self.candidate?.macApproved = true
        pairing?.step = .waitingForPad(name: candidate.name)
        finishIfAgreed()
    }

    /// Recusa o iPad ou fecha a janela.
    public func reject() { endPairing(nil, tellPad: .rejected) }

    /// `failure` nulo fecha a janela sem mostrar erro.
    private func endPairing(_ failure: PairingFailure?, tellPad refusal: Refusal? = nil) {
        guard pairing != nil else { return }
        let channel = candidate?.channel
        candidate = nil; hopefuls = []; secret = nil
        pairingExpiry.cancel()
        if let failure { pairing?.step = .failed(failure) } else { pairing = nil }
        if let refusal { channel?.refuse(refusal) }
        advertise()
    }

    private func pair(_ message: PairMessage, _ channel: LinkChannel) {
        guard isPairingOpen, let pairing else { return channel.refuse(.expired) }
        switch message {
        case .requestQR(let name, let proof):
            guard pairing.method == .qr else { return channel.refuse(.methodNotAllowed) }
            guard candidate == nil, let secret else { return channel.refuse(.expired) }
            // O segredo tem 128 bits ao acaso: fechar a janela só ajudava quem a quisesse estragar.
            guard let context = context(channel), context.isValid(proof: proof, secret: secret) else { return channel.refuse(.wrongProof) }
            self.secret = nil
            var new = Candidate(channel: channel, name: displayName(name))
            new.padConfirmed = true
            consider(new)
            self.pairing?.step = .askToAllow(name: new.name)

        case .requestCode(let name):
            guard pairing.method == .code else { return channel.refuse(.methodNotAllowed) }
            guard candidate == nil else { return channel.refuse(.busy) }
            guard let context = context(channel), !hopefuls.contains(where: { $0.channel === channel }) else { return channel.close(.protocolViolation) }
            let new = Candidate(channel: channel, name: displayName(name), macNonce: randomBytes(32))
            hopefuls.append(new)
            channel.setDeadline(environment.automaticStep)
            channel.send(.commitment(context.commitment(macNonce: new.macNonce)))

        case .padNonce(let nonce):
            guard let index = hopefuls.firstIndex(where: { $0.channel === channel }), nonce.count == 32,
                  let context = context(channel) else { return channel.close(.protocolViolation) }
            // Só um chega a ver o número: cada tentativa de o adivinhar aparece no ecrã.
            guard candidate == nil else { return channel.refuse(.busy) }
            var new = hopefuls.remove(at: index)
            new.padNonce = nonce
            consider(new)
            channel.send(.reveal(new.macNonce))
            self.pairing?.step = .compare(name: new.name, code: context.code(macNonce: new.macNonce, padNonce: nonce))

        case .confirmed:
            guard candidate?.channel === channel, candidate?.padNonce != nil else { return channel.close(.protocolViolation) }
            candidate?.padConfirmed = true
            finishIfAgreed()

        case .commitment, .reveal, .accepted, .refused:
            channel.close(.protocolViolation)
        }
    }

    private func context(_ channel: LinkChannel) -> PairingContext? {
        guard let mac = try? identity.local().fingerprint else { return nil }
        return PairingContext(mac: mac, pad: channel.peer, exporter: channel.exporter)
    }

    /// Dá tempo para o utilizador responder, mesmo que o código tenha sido lido no fim do prazo.
    private func consider(_ new: Candidate) {
        candidate = new
        new.channel.setDeadline(nil)
        let left = pairing.map { Duration.seconds($0.expiresAt.timeIntervalSinceNow) } ?? .zero
        let limit = max(left, environment.approvalTime)
        pairing?.expiresAt = .now + limit.seconds
        pairingExpiry.schedule(limit) { [weak self] in self?.endPairing(.expired, tellPad: .expired) }
    }

    private func finishIfAgreed() {
        guard let candidate, candidate.macApproved, candidate.padConfirmed else { return }
        do {
            try identity.trust(candidate.channel.peer, name: candidate.name)
        } catch {
            return endPairing(.couldNotSave, tellPad: .couldNotSave)
        }
        candidate.channel.isAuthorised = true
        candidate.channel.setDeadline(environment.handshake)
        candidate.channel.send(.accepted)
        endPairing(nil)
    }
}

extension Duration {
    var seconds: TimeInterval { self / .seconds(1) }
}
