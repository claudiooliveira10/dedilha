import Foundation
import Network
import Observation
import PainelModel

/// Um Mac com a app aberta nesta rede.
public struct DiscoveredMac: Sendable, Identifiable, Hashable {
    /// Nome aleatório do serviço, novo em cada arranque do Mac.
    public let id: String
    /// O nome verdadeiro só é público enquanto o Mac está a emparelhar; fora disso é um nome genérico.
    public let name: String
    /// O Mac tem a janela de emparelhamento aberta.
    public let isPairing: Bool
    /// No Mac foi escolhida a comparação de algarismos; `pairWithCode` só funciona assim.
    public let acceptsCode: Bool
    let endpoint: NWEndpoint

    init(id: String, name: String?, isPairing: Bool, acceptsCode: Bool, endpoint: NWEndpoint) {
        self.id = id
        let clean = displayName(name ?? "")
        self.name = clean.isEmpty ? String(localized: "Mac", bundle: .module) : clean
        self.isPairing = isPairing; self.acceptsCode = acceptsCode; self.endpoint = endpoint
    }

    init?(_ result: NWBrowser.Result) {
        guard case .service(let instance, _, _, _) = result.endpoint else { return nil }
        var record = NWTXTRecord()
        if case .bonjour(let found) = result.metadata { record = found }
        self.init(id: instance, name: record["n"], isPairing: record["m"] != nil, acceptsCode: record["m"] == "code", endpoint: result.endpoint)
    }
}

/// Lado do iPad: procura o Mac, liga-se e volta a ligar sozinho.
@MainActor @Observable public final class PadClient: LinkSession {
    public private(set) var status = LinkStatus.idle
    public var trusted: [TrustedPeer] { identity.trusted }
    public private(set) var discovered: [DiscoveredMac] = []
    /// Emparelhamento a mostrar no ecrã; `nil` quando não há ou terminou bem.
    public private(set) var pairing: PadPairing?

    private enum Purpose {
        case trusted
        case qr(QRPayload)
        case code
    }

    private let identity: DeviceIdentityStore
    private let name: String
    @ObservationIgnored private let environment: LinkEnvironment
    @ObservationIgnored private let hub = MessageHub()
    @ObservationIgnored private var lifecycle: AppLifecycle?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isSuspended = false
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var channel: LinkChannel?
    /// O Mac já respondeu `welcome` nesta ligação.
    @ObservationIgnored private var isWelcomed = false
    @ObservationIgnored private var target: DiscoveredMac?
    @ObservationIgnored private var awaitedQR: QRPayload?
    @ObservationIgnored private var commitment: Data?
    @ObservationIgnored private var padNonce = Data()
    @ObservationIgnored private var isCodeConfirmed = false
    /// Serviços que não têm nenhuma das chaves de confiança.
    @ObservationIgnored private var strangers: Set<String> = []
    /// Não responderam: muitas vezes é o anúncio antigo de um Mac que reiniciou e ainda não saiu da rede.
    @ObservationIgnored private var unreachable: Set<String> = []
    @ObservationIgnored private var preferred: String?
    /// O Mac esqueceu este iPad, ou as versões não combinam: insistir não resolve.
    @ObservationIgnored private var isHalted = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private let retry = Delayed()
    @ObservationIgnored private let browserRetry = Delayed()
    @ObservationIgnored private let searchLimit = Delayed()
    @ObservationIgnored private let impatience = Delayed()
    @ObservationIgnored private var isOverdue = false
    @ObservationIgnored private var unanswered: Set<UUID> = []

    public convenience init(identity: DeviceIdentityStore, name: String) {
        self.init(identity: identity, name: name, environment: LinkEnvironment())
    }

    init(identity: DeviceIdentityStore, name: String, environment: LinkEnvironment) {
        self.identity = identity; self.name = displayName(name); self.environment = environment
        // Para a lista aparecer antes de ligar; uma falha aqui volta a surgir, com aviso, ao começar.
        try? identity.loadTrust()
    }

    public func messages() -> AsyncStream<LinkMessage> { hub.stream() }

    /// Sem ligação, um `perform` recebe logo `failed(.notConnected)`: nunca fica guardado para depois.
    public func send(_ m: LinkMessage) {
        if isWelcomed, let channel {
            if case .perform(let id, _) = m { unanswered.insert(id) }
            channel.send(m)
        } else if case .perform(let id, _) = m {
            hub.yield(.outcome(requestID: id, .failed(.notConnected)))
        }
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        lifecycle = AppLifecycle(suspend: { [weak self] in self?.suspend() }, resume: { [weak self] in self?.resume() })
        resume()
    }

    public func stop() {
        suspend()
        isRunning = false
        lifecycle = nil
        pairing = nil
    }

    private func suspend() {
        isSuspended = true
        if isPairing { failPairing(.connectionLost) }
        retry.cancel(); browserRetry.cancel(); searchLimit.cancel(); impatience.cancel()
        browser?.cancel()
        browser = nil
        discovered = []
        channel?.close()
        status = .idle
    }

    private func resume() {
        guard isRunning else { return }
        isSuspended = false
        isHalted = false
        failures = 0
        strangers = []
        unreachable = []
        do {
            try identity.loadTrust()
            _ = try identity.local()
        } catch {
            status = .problem(.network(error.localizedDescription))
            retry.schedule(environment.backoff.last ?? .seconds(5)) { [weak self] in self?.resume() }
            return
        }
        status = .searching
        startBrowser()
        connectNext()
    }

    public func forget(_ id: DeviceID) {
        var problem: LinkProblem?
        do { try identity.forget(id) } catch { problem = .network(error.localizedDescription) }
        if let channel, channel.isAuthorised, !identity.isTrusted(channel.peer) { channel.close() }
        if let problem { status = .problem(problem) }
        else if isRunning, !isSuspended, identity.trusted.isEmpty { isHalted = false; status = .searching }
    }

    /// Liga a este Mac, se já estiver emparelhado.
    public func connect(_ mac: DiscoveredMac) {
        guard !isPairing else { return }
        start()
        preferred = mac.id
        isHalted = false
        failures = 0
        strangers.remove(mac.id)
        unreachable.remove(mac.id)
        channel?.close()
        guard !identity.trusted.isEmpty else { status = .problem(.notTrusted); return }
        retry.cancel()
        open(mac, .trusted)
    }

    // MARK: Procurar

    private func startBrowser() {
        guard browser == nil, !environment.loopbackOnly else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: linkServiceType, domain: nil), using: .tcp)
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                self.browserChanged(state)
            }
        }
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                self.found(results.compactMap(DiscoveredMac.init))
            }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    private func browserChanged(_ state: NWBrowser.State) {
        switch state {
        case .ready:
            if case .problem(.localNetworkDenied) = status { status = .searching; connectNext() }
        case .waiting(let error):
            if isLocalNetworkDenied(error) { localNetworkDenied() }
        case .failed(let error):
            browser = nil
            if isLocalNetworkDenied(error) { localNetworkDenied() }
            browserRetry.schedule(environment.backoff.last ?? .seconds(5)) { [weak self] in self?.startBrowser() }
        default: break
        }
    }

    private func localNetworkDenied() {
        guard !isWelcomed else { return }
        searchLimit.cancel()
        status = .problem(.localNetworkDenied)
        if isPairing { failPairing(.localNetworkDenied) }
    }

    func found(_ macs: [DiscoveredMac]) {
        let new = Set(macs.map(\.id)).subtracting(discovered.map(\.id))
        discovered = macs.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        strangers.formIntersection(macs.map(\.id))
        unreachable.formIntersection(macs.map(\.id))
        connectToAwaitedQR()
        if !new.isEmpty { failures = 0; connectNext() }
        leaveIfStuck()
    }

    /// Larga um Mac que não responde se houver outro por tentar.
    private func leaveIfStuck() {
        guard isOverdue, !isPairing, let channel, !channel.isAuthorised, let target,
              discovered.contains(where: { $0.id != target.id && !strangers.contains($0.id) && !unreachable.contains($0.id) }) else { return }
        unreachable.insert(target.id)
        self.channel = nil
        channel.close()
        connectNext()
    }

    /// Tenta os Macs encontrados; a chave fixada decide qual é o nosso.
    private func connectNext() {
        guard isRunning, !isSuspended, !isHalted, !isPairing, channel == nil, !identity.trusted.isEmpty else { return }
        let known = discovered.filter { !strangers.contains($0.id) }
        var candidates = known.filter { !unreachable.contains($0.id) }
        if candidates.isEmpty { unreachable = []; candidates = known }
        guard let mac = candidates.first(where: { $0.id == preferred }) ?? candidates.first else {
            if status == .problem(.localNetworkDenied) || status == .problem(.macNotFound) { return }
            status = .searching
            searchLimit.schedule(environment.search) { [weak self] in
                guard let self, status == .searching, !identity.trusted.isEmpty else { return }
                status = .problem(.macNotFound)
            }
            return
        }
        retry.cancel()
        open(mac, .trusted)
    }

    private func retryLater() {
        failures += 1
        retry.schedule(environment.retryDelay(after: failures)) { [weak self] in self?.connectNext() }
    }

    // MARK: Ligar

    private func open(_ mac: DiscoveredMac, _ purpose: Purpose) {
        searchLimit.cancel()
        do {
            let channel = try LinkChannel.client(to: mac.endpoint, identity: try identity.local()) { [weak self] fingerprint in
                switch purpose {
                case .trusted: self?.identity.isTrusted(fingerprint) ?? false
                case .qr(let payload): fingerprint == payload.fingerprint
                case .code: true // provisório: só vale depois de comparar os algarismos
                }
            }
            self.channel = channel
            target = mac
            channel.onReady = { [weak self, unowned channel] in self?.ready(channel, purpose) }
            channel.onPairing = { [weak self, unowned channel] in self?.pair($0, channel, purpose) }
            channel.onMessage = { [weak self, unowned channel] in self?.received($0, channel) }
            channel.onLocalNetworkDenied = { [weak self] in self?.localNetworkDenied() }
            channel.onClose = { [weak self, unowned channel] in self?.closed(channel, $0) }
            status = .connecting(name: mac.name)
            isOverdue = false
            if case .trusted = purpose { impatience.schedule(environment.patience) { [weak self] in self?.isOverdue = true; self?.leaveIfStuck() } }
            channel.start(deadline: environment.handshake)
        } catch {
            status = .problem(.network(error.localizedDescription))
            if isPairing { failPairing(.couldNotSave) }
        }
    }

    private func ready(_ channel: LinkChannel, _ purpose: Purpose) {
        switch purpose {
        case .trusted: greet(channel)
        case .qr(let payload):
            guard let context = context(channel) else { return channel.close(.protocolViolation) }
            channel.send(.requestQR(name: name, proof: context.proof(secret: payload.secret)))
            pairing = .waitingForApproval(name: target?.name ?? "")
            // O prazo é do Mac, que avisa quando termina; este só cobre um Mac que desaparece.
            channel.setDeadline(environment.pairingWindow + environment.approvalTime)
        case .code:
            channel.send(.requestCode(name: name))
        }
    }

    /// TLS pronto não chega: "ligado" só depois de `welcome`.
    private func greet(_ channel: LinkChannel) {
        guard let info = try? identity.info(name: name) else { return channel.close() }
        channel.isAuthorised = true
        channel.setDeadline(environment.handshake)
        channel.send(.hello(info))
    }

    private func received(_ message: LinkMessage, _ channel: LinkChannel) {
        if case .welcome(let info) = message { return welcomed(info, channel) }
        guard isWelcomed else { return channel.close(.protocolViolation) }
        switch message {
        case .hello, .perform: return channel.close(.protocolViolation) // o Mac nunca manda no iPad
        case .outcome(let id, let outcome): if outcome != .running { unanswered.remove(id) }
        default: break
        }
        hub.yield(message)
    }

    private func welcomed(_ info: PeerInfo, _ channel: LinkChannel) {
        guard info.device == DeviceIdentityStore.deviceID(for: channel.peer) else { return channel.close(.protocolViolation) }
        guard info.protocolVersion == PeerInfo.currentProtocol else { return channel.close(.refused(.versionMismatch)) }
        let mac = PeerInfo(device: info.device, name: displayName(info.name))
        do { try identity.trust(channel.peer, name: mac.name) } catch { linkLog.error("Could not update the paired Mac's name") }
        channel.setDeadline(nil)
        channel.startHeartbeat(environment, sendsPings: true)
        failures = 0
        preferred = target?.id
        unreachable = []
        isWelcomed = true
        status = .connected(mac)
        hub.yield(.welcome(mac))
    }

    private func closed(_ channel: LinkChannel, _ reason: CloseReason) {
        guard self.channel === channel else { return }
        self.channel = nil
        if !isWelcomed, let target { unreachable.insert(target.id) }
        isWelcomed = false
        // O Mac pode ou não ter executado estes pedidos; não se repetem.
        for id in unanswered { hub.yield(.outcome(requestID: id, .failed(.notConnected))) }
        unanswered = []
        if isPairing { failPairing(failure(for: reason)) }
        guard isRunning, !isSuspended else { return }

        switch reason {
        case .local: status = .searching
        case .wrongPeer:
            if let target { strangers.insert(target.id) }
            status = .searching
            return connectNext()
        case .rejectedByPeer, .refused(.notTrusted): halt(.notTrusted)
        case .refused(.versionMismatch): halt(.versionMismatch)
        case .localNetworkDenied: status = .problem(.localNetworkDenied)
        case .timedOut where status == .problem(.localNetworkDenied): break
        case .network(let message): status = .problem(.network(message))
        case .timedOut, .refused, .protocolViolation:
            status = .problem(.network(String(localized: "The Mac stopped answering.", bundle: .module)))
        }
        if !identity.trusted.isEmpty { retryLater() } else if status != .problem(.localNetworkDenied) { status = .searching }
    }

    private func halt(_ problem: LinkProblem) {
        guard !identity.trusted.isEmpty else { return }
        isHalted = true
        status = .problem(problem)
    }

    // MARK: Emparelhar

    private var isPairing: Bool {
        switch pairing {
        case nil, .failed: false
        default: true
        }
    }

    /// Emparelha com o texto lido do código QR do Mac.
    public func pair(qr: String) {
        guard let payload = QRPayload(text: qr) else { return preparePairing(.failed(.invalidQR)) }
        preparePairing(.findingMac)
        awaitedQR = payload
        searchLimit.schedule(environment.search) { [weak self] in
            guard let self, pairing == .findingMac else { return }
            failPairing(.macNotFound)
            connectNext()
        }
        connectToAwaitedQR()
    }

    /// Emparelha sem câmara: no Mac tem de estar escolhida a comparação de algarismos.
    public func pairWithCode(_ mac: DiscoveredMac) {
        preparePairing(.connecting(name: mac.name))
        open(mac, .code)
    }

    /// O utilizador confirma que os algarismos são iguais nos dois ecrãs.
    public func confirmCode() {
        guard case .compare(let name, _) = pairing, let channel else { return }
        isCodeConfirmed = true
        pairing = .waitingForApproval(name: name)
        channel.send(.confirmed)
    }

    /// Cancela, ou fecha o aviso de um emparelhamento que falhou.
    public func cancelPairing() {
        let wasPairing = isPairing
        awaitedQR = nil
        pairing = nil
        if wasPairing { channel?.close() }
        connectNext()
    }

    private func preparePairing(_ step: PadPairing) {
        start()
        awaitedQR = nil; commitment = nil; padNonce = Data(); isCodeConfirmed = false
        if case .failed = step { pairing = step; return }
        pairing = nil
        channel?.close()
        retry.cancel(); searchLimit.cancel()
        pairing = step
    }

    private func failPairing(_ failure: PairingFailure) {
        awaitedQR = nil
        pairing = .failed(failure)
    }

    private func connectToAwaitedQR() {
        guard let payload = awaitedQR, let mac = discovered.first(where: { $0.id == payload.instance }) else { return }
        awaitedQR = nil
        pairing = .connecting(name: mac.name)
        open(mac, .qr(payload))
    }

    private func context(_ channel: LinkChannel) -> PairingContext? {
        guard let pad = try? identity.local().fingerprint else { return nil }
        return PairingContext(mac: channel.peer, pad: pad, exporter: channel.exporter)
    }

    private func pair(_ message: PairMessage, _ channel: LinkChannel, _ purpose: Purpose) {
        guard isPairing, let context = context(channel) else { return channel.close(.protocolViolation) }
        switch (message, purpose) {
        case (.commitment(let value), .code) where commitment == nil:
            commitment = value
            padNonce = randomBytes(32)
            channel.send(.padNonce(padNonce))
        case (.reveal(let macNonce), .code):
            guard let commitment, case .connecting(let name) = pairing, macNonce.count == 32,
                  context.commitment(macNonce: macNonce) == commitment else { return channel.close(.protocolViolation) }
            channel.setDeadline(environment.pairingWindow + environment.approvalTime)
            pairing = .compare(name: name, code: context.code(macNonce: macNonce, padNonce: padNonce))
        case (.accepted, .qr): finishPairing(channel)
        // Um Mac falso podia responder antes de o utilizador comparar.
        case (.accepted, .code) where isCodeConfirmed: finishPairing(channel)
        default: channel.close(.protocolViolation)
        }
    }

    private func finishPairing(_ channel: LinkChannel) {
        do {
            try identity.trust(channel.peer, name: target?.name ?? "")
        } catch {
            failPairing(.couldNotSave)
            return channel.close()
        }
        pairing = nil
        isHalted = false
        strangers = []
        greet(channel)
    }

    private func failure(for reason: CloseReason) -> PairingFailure {
        switch reason {
        case .wrongPeer, .protocolViolation: .notSecure
        // Fora da janela de emparelhamento, o Mac recusa logo as chaves que não conhece.
        case .rejectedByPeer: .expired
        case .refused(let refusal): PairingFailure(refusal)
        case .localNetworkDenied: .localNetworkDenied
        case .local, .timedOut, .network: .connectionLost
        }
    }
}
