import CryptoKit
import Foundation
import Network
import PainelModel
import Testing
@testable import PainelLink

/// Guarda em memória; os testes não tocam no porta-chaves.
final class MemoryStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    var failsReading = false
    func read(_ account: String) throws -> Data? {
        if failsReading { throw IdentityError.keychain(errSecInteractionNotAllowed) }
        return lock.withLock { items[account] }
    }
    func write(_ data: Data, _ account: String) throws { lock.withLock { items[account] = data } }
}

@MainActor final class Inbox {
    var all: [LinkMessage] = []
    private var task: Task<Void, Never>?
    init(_ session: any LinkSession) {
        let stream = session.messages()
        task = Task { @MainActor [weak self] in for await m in stream { self?.all.append(m) } }
    }
    deinit { task?.cancel() }
    var performs: [UUID] { all.compactMap { if case .perform(let id, _) = $0 { id } else { nil } } }
    var failures: [UUID] { all.compactMap { if case .outcome(let id, .failed(.notConnected)) = $0 { id } else { nil } } }
}

@MainActor func eventually(_ limit: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
    let end = ContinuousClock.now + limit
    while ContinuousClock.now < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

extension LinkStatus { var isConnected: Bool { if case .connected = self { true } else { false } } }

/// Um Mac e um iPad ligados por 127.0.0.1, com TLS verdadeiro.
@MainActor final class Pair {
    let macIdentity = DeviceIdentityStore(secrets: MemoryStore())
    let padStore = MemoryStore()
    let padIdentity: DeviceIdentityStore
    var environment: LinkEnvironment
    var mac: MacHost
    let pad: PadClient

    init(_ change: (inout LinkEnvironment) -> Void = { _ in }) async {
        var e = LinkEnvironment()
        e.loopbackOnly = true
        e.backoff = [.milliseconds(50)]
        e.search = .milliseconds(500)
        change(&e)
        environment = e
        padIdentity = DeviceIdentityStore(secrets: padStore)
        mac = MacHost(identity: macIdentity, name: "Test Mac", environment: e)
        pad = PadClient(identity: padIdentity, name: "Test iPad", environment: e)
        mac.start(); pad.start()
        await show()
    }

    func show() async {
        #expect(await eventually { self.mac.port.map { $0.rawValue != 0 } ?? false })
        pad.found([seen()])
    }

    func seen(port: NWEndpoint.Port? = nil) -> DiscoveredMac {
        DiscoveredMac(id: mac.serviceInstance, name: "Test Mac", isPairing: true, acceptsCode: true,
                      endpoint: .hostPort(host: "127.0.0.1", port: port ?? mac.port!))
    }

    func pairByQR() async throws {
        mac.beginPairing()
        pad.pair(qr: try #require(mac.pairing?.qr))
        #expect(await eventually { self.mac.pairing?.step == .askToAllow(name: "Test iPad") })
        mac.approve()
        #expect(await eventually { self.pad.status.isConnected && self.mac.status.isConnected })
    }

    func restartMac() async {
        mac.stop()
        #expect(await eventually { !self.pad.status.isConnected })
        mac = MacHost(identity: macIdentity, name: "Test Mac", environment: environment)
        mac.start()
    }

    func end() { pad.stop(); mac.stop() }
}

/// Cliente ou servidor manual, para fazer de atacante.
@MainActor final class Raw {
    let channel: LinkChannel
    var ready = false
    var closed: CloseReason?
    var pairMessages: [PairMessage] = []
    var messages: [LinkMessage] = []

    init(_ channel: LinkChannel) {
        self.channel = channel
        channel.onReady = { [weak self] in self?.ready = true }
        channel.onPairing = { [weak self] in self?.pairMessages.append($0) }
        channel.onMessage = { [weak self] in self?.messages.append($0) }
        channel.onClose = { [weak self] in self?.closed = $0 }
        channel.start(deadline: .seconds(5))
    }

    convenience init(port: NWEndpoint.Port, identity: DeviceIdentityStore = .init(secrets: MemoryStore())) throws {
        self.init(try .client(to: .hostPort(host: "127.0.0.1", port: port), identity: try identity.local()) { _ in true })
    }
}

@MainActor func fakeServer(_ identity: DeviceIdentityStore, _ accept: @escaping @MainActor (LinkChannel) -> Void) async throws -> NWListener {
    let parameters = try LinkChannel.parameters(identity: try identity.local()) { _ in true }
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let listener = try NWListener(using: parameters)
    listener.newConnectionHandler = { c in MainActor.assumeIsolated { accept(LinkChannel(c)) } }
    listener.start(queue: .main)
    #expect(await eventually { listener.port.map { $0.rawValue != 0 } ?? false })
    return listener
}

@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct LinkTests {
    // MARK: Emparelhar

    @Test func qrPairingConnectsAndCarriesMessages() async throws {
        let p = await Pair(); defer { p.end() }
        let atMac = Inbox(p.mac), atPad = Inbox(p.pad)
        p.mac.beginPairing()
        p.pad.pair(qr: try #require(p.mac.pairing?.qr))
        #expect(await eventually { p.mac.pairing?.step == .askToAllow(name: "Test iPad") })
        #expect(p.mac.trusted.isEmpty && p.pad.trusted.isEmpty && !p.pad.status.isConnected)
        p.mac.approve()
        #expect(await eventually { p.pad.status.isConnected && p.mac.status.isConnected })
        #expect(p.pad.pairing == nil && p.mac.pairing == nil)
        #expect(p.mac.trusted.map(\.id) == [try p.padIdentity.info(name: "").device])

        let id = UUID()
        p.pad.send(.perform(requestID: id, action: .volume(.up)))
        #expect(await eventually { atMac.performs == [id] })
        p.mac.send(.outcome(requestID: id, .done))
        #expect(await eventually { atPad.all.contains { if case .outcome(id, .done) = $0 { true } else { false } } })
    }

    @Test func rejectingOnTheMacPairsNothing() async throws {
        let p = await Pair(); defer { p.end() }
        p.mac.beginPairing()
        p.pad.pair(qr: try #require(p.mac.pairing?.qr))
        #expect(await eventually { p.mac.pairing?.step == .askToAllow(name: "Test iPad") })
        p.mac.reject()
        #expect(await eventually { p.pad.pairing == .failed(.rejected) })
        #expect(p.mac.trusted.isEmpty && p.pad.trusted.isEmpty)
    }

    @Test func expiredQRIsRefused() async throws {
        let p = await Pair { $0.pairingWindow = .milliseconds(150) }; defer { p.end() }
        p.mac.beginPairing()
        let qr = try #require(p.mac.pairing?.qr)
        #expect(await eventually { p.mac.pairing?.step == .failed(.expired) })
        p.pad.pair(qr: qr)
        #expect(await eventually { p.pad.pairing == .failed(.expired) })
        #expect(p.mac.trusted.isEmpty && p.pad.trusted.isEmpty)
    }

    @Test func usedQRIsRefusedEvenWhileTheWindowIsOpen() async throws {
        let p = await Pair(); defer { p.end() }
        p.mac.beginPairing()
        let qr = try #require(p.mac.pairing?.qr)
        p.pad.pair(qr: qr)
        #expect(await eventually { p.mac.pairing?.step == .askToAllow(name: "Test iPad") })
        let second = PadClient(identity: .init(secrets: MemoryStore()), name: "Other", environment: p.environment)
        defer { second.stop() }
        second.start(); second.found([p.seen()])
        second.pair(qr: qr)
        #expect(await eventually { second.pairing == .failed(.expired) })
        #expect(p.mac.pairing?.step == .askToAllow(name: "Test iPad"))
        p.mac.approve()
        #expect(await eventually { p.pad.status.isConnected })
        #expect(p.mac.trusted.count == 1)
    }

    @Test func wrongProofsDoNotSpoilThePairing() async throws {
        let p = await Pair(); defer { p.end() }
        p.mac.beginPairing()
        for _ in 0..<5 {
            let raw = try Raw(port: p.mac.port!)
            #expect(await eventually { raw.ready })
            raw.channel.send(.requestQR(name: "Guess", proof: randomBytes(32)))
            #expect(await eventually { raw.closed == .refused(.wrongProof) })
        }
        #expect(p.mac.pairing?.step == .waiting)
        p.pad.pair(qr: try #require(p.mac.pairing?.qr))
        #expect(await eventually { p.mac.pairing?.step == .askToAllow(name: "Test iPad") })
    }

    @Test func strangerCannotTakeThePlaceInCodePairing() async throws {
        let p = await Pair { $0.automaticStep = .milliseconds(500) }; defer { p.end() }
        p.mac.beginPairing(method: .code)
        let stranger = try Raw(port: p.mac.port!)
        #expect(await eventually { stranger.ready })
        stranger.channel.send(.requestCode(name: "Stranger"))
        #expect(await eventually { stranger.pairMessages.count == 1 })
        #expect(p.mac.pairing?.step == .waiting)
        // Fica calado e perde a vez, sem estragar a janela.
        #expect(await eventually(.seconds(2)) { stranger.closed != nil })
        #expect(p.mac.pairing?.step == .waiting)

        let second = try Raw(port: p.mac.port!)
        #expect(await eventually { second.ready })
        second.channel.send(.requestCode(name: "Stranger"))
        #expect(await eventually { second.pairMessages.count == 1 })
        p.pad.pairWithCode(p.seen())
        #expect(await eventually { if case .compare("Test iPad", _) = p.mac.pairing?.step { true } else { false } })
        // Já há um número no ecrã: este não chega a ver o seu.
        second.channel.send(.padNonce(randomBytes(32)))
        #expect(await eventually { second.closed == .refused(.busy) })
        p.mac.approve(); p.pad.confirmCode()
        #expect(await eventually { p.pad.status.isConnected })
        #expect(p.mac.trusted.map(\.name) == ["Test iPad"])
    }

    @Test func proofFromAnotherSessionIsRefused() async throws {
        let p = await Pair(); defer { p.end() }
        p.mac.beginPairing()
        let secret = try #require(QRPayload(text: p.mac.pairing?.qr ?? "")).secret
        let identity = DeviceIdentityStore(secrets: MemoryStore())
        let first = try Raw(port: p.mac.port!, identity: identity), second = try Raw(port: p.mac.port!, identity: identity)
        #expect(await eventually { first.ready && second.ready })
        #expect(first.channel.exporter != second.channel.exporter)
        let context = PairingContext(mac: first.channel.peer, pad: try identity.local().fingerprint, exporter: first.channel.exporter)
        second.channel.send(.requestQR(name: "Relay", proof: context.proof(secret: secret)))
        #expect(await eventually { second.closed == .refused(.wrongProof) })
        first.channel.close()
    }

    @Test func codePairingNeedsBothSides() async throws {
        let p = await Pair(); defer { p.end() }
        p.mac.beginPairing(method: .code)
        p.pad.pairWithCode(p.seen())
        #expect(await eventually {
            guard case .compare(_, let a) = p.pad.pairing, case .compare(_, let b) = p.mac.pairing?.step else { return false }
            return a == b && a.count == 6
        })
        p.mac.approve()
        try await Task.sleep(for: .milliseconds(150))
        #expect(p.mac.trusted.isEmpty && p.pad.trusted.isEmpty)
        p.pad.confirmCode()
        #expect(await eventually { p.pad.status.isConnected && p.mac.status.isConnected })
    }

    @Test func codeIsRefusedUnlessChosenOnTheMac() async throws {
        let p = await Pair(); defer { p.end() }
        p.mac.beginPairing()
        p.pad.pairWithCode(p.seen())
        #expect(await eventually { p.pad.pairing == .failed(.methodNotAllowed) })
    }

    @Test(arguments: [true, false]) func dishonestMacIsRefusedInCodePairing(tampersCommitment: Bool) async throws {
        let p = await Pair(); defer { p.end() }
        let fake = DeviceIdentityStore(secrets: MemoryStore())
        var server: Raw?
        let listener = try await fakeServer(fake) { server = Raw($0) }
        defer { listener.cancel() }
        p.pad.pairWithCode(p.seen(port: listener.port))
        #expect(await eventually { server?.pairMessages.count == 1 })
        let channel = try #require(server).channel
        if tampersCommitment {
            // Compromete-se com um número e revela outro, escolhido depois de ver o do iPad.
            let context = PairingContext(mac: try fake.local().fingerprint, pad: channel.peer, exporter: channel.exporter)
            channel.send(.commitment(context.commitment(macNonce: randomBytes(32))))
            #expect(await eventually { server?.pairMessages.count == 2 })
            channel.send(.reveal(randomBytes(32)))
        } else {
            channel.send(.accepted) // sem comparação do utilizador
        }
        #expect(await eventually { p.pad.pairing == .failed(.notSecure) })
        #expect(p.pad.trusted.isEmpty)
    }

    @Test func codeDependsOnTheSession() {
        let mac = randomBytes(32), pad = randomBytes(32), a = randomBytes(32), b = randomBytes(32)
        let codes = Set((0..<8).map { _ in PairingContext(mac: mac, pad: pad, exporter: randomBytes(32)).code(macNonce: a, padNonce: b) })
        #expect(codes.count > 1 && codes.allSatisfy { $0.count == 6 })
    }

    // MARK: Aparelhos desconhecidos

    @Test func unknownClientIsRefusedOutsideTheWindow() async throws {
        let p = await Pair(); defer { p.end() }
        let inbox = Inbox(p.mac)
        let raw = try Raw(port: p.mac.port!)
        raw.channel.isAuthorised = true
        #expect(await eventually { raw.ready || raw.closed != nil })
        raw.channel.send(.perform(requestID: UUID(), action: .volume(.up)))
        #expect(await eventually { raw.closed == .rejectedByPeer })
        #expect(inbox.all.isEmpty)
    }

    @Test func unpairedPeerNeverReachesMessagesWhilePairing() async throws {
        let p = await Pair(); defer { p.end() }
        let inbox = Inbox(p.mac)
        p.mac.beginPairing()
        let identity = DeviceIdentityStore(secrets: MemoryStore())
        let raw = try Raw(port: p.mac.port!, identity: identity)
        raw.channel.isAuthorised = true
        #expect(await eventually { raw.ready })
        raw.channel.send(.hello(try identity.info(name: "Intruder")))
        raw.channel.send(.perform(requestID: UUID(), action: .volume(.up)))
        #expect(await eventually { raw.closed != nil })
        #expect(inbox.all.isEmpty && raw.messages.isEmpty && !p.mac.status.isConnected)
    }

    @Test func fakeServerIsRefused() async throws {
        let p = await Pair(); defer { p.end() }
        try await p.pairByQR()
        let port = try #require(p.mac.port)
        p.mac.stop()
        #expect(await eventually { !p.pad.status.isConnected })
        var reached = false
        let listener = try await fakeServer(.init(secrets: MemoryStore())) { channel in
            channel.onReady = { reached = true }
            channel.start(deadline: .seconds(2))
        }
        defer { listener.cancel() }
        #expect(listener.port != port)
        p.pad.connect(p.seen(port: listener.port))
        #expect(await eventually { p.pad.status == .problem(.macNotFound) })
        #expect(!reached && p.pad.trusted.count == 1)
    }

    /// Um alerta "acesso negado" sem prova de identidade não pode fazer o iPad desistir do seu Mac.
    @Test func strangerCannotSayTheMacForgotUs() async throws {
        let p = await Pair(); defer { p.end() }
        try await p.pairByQR()
        let stranger = try NWListener(using: .tcp)
        stranger.newConnectionHandler = { c in
            c.start(queue: .main)
            c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                c.send(content: Data([0x15, 3, 3, 0, 2, 2, 49]), completion: .idempotent)
            }
        }
        stranger.start(queue: .main); defer { stranger.cancel() }
        #expect(await eventually { stranger.port.map { $0.rawValue != 0 } ?? false })
        let fake = DiscoveredMac(id: "fake", name: "Fake", isPairing: false, acceptsCode: false, endpoint: .hostPort(host: "127.0.0.1", port: stranger.port!))
        p.pad.found([fake])
        await p.restartMac()
        #expect(await eventually { if case .problem(.network) = p.pad.status { true } else { false } })
        #expect(await eventually { p.mac.port.map { $0.rawValue != 0 } ?? false })
        p.pad.found([fake, p.seen()])
        #expect(await eventually { p.pad.status.isConnected })
    }

    @Test func iPadIsToldWhenTheMacForgotItWhileAway() async throws {
        let p = await Pair(); defer { p.end() }
        try await p.pairByQR()
        p.mac.stop()
        #expect(await eventually { !p.pad.status.isConnected })
        p.mac.forget(try p.padIdentity.info(name: "").device)
        p.mac = MacHost(identity: p.macIdentity, name: "Test Mac", environment: p.environment)
        p.mac.start()
        await p.show()
        #expect(await eventually { p.pad.status == .problem(.notTrusted) })
    }

    @Test func idleConnectionsDoNotLockOutThePairedPad() async throws {
        let p = await Pair(); defer { p.end() }
        try await p.pairByQR()
        await p.restartMac()
        #expect(await eventually { p.mac.port.map { $0.rawValue != 0 } ?? false })
        let idle = (0..<40).map { _ in NWConnection(host: "127.0.0.1", port: p.mac.port!, using: .tcp) }
        defer { idle.forEach { $0.cancel() } }
        idle.forEach { $0.start(queue: .main) }
        #expect(await eventually { idle.allSatisfy { $0.state == .ready } })
        await p.show()
        #expect(await eventually(.seconds(2)) { p.pad.status.isConnected && p.mac.status.isConnected })
    }

    @Test func fakeServerWithACopiedQRInstanceIsRefused() async throws {
        let p = await Pair(); defer { p.end() }
        p.mac.beginPairing()
        let listener = try await fakeServer(.init(secrets: MemoryStore())) { $0.start(deadline: .seconds(2)) }
        defer { listener.cancel() }
        p.pad.found([p.seen(port: listener.port)])
        p.pad.pair(qr: try #require(p.mac.pairing?.qr))
        #expect(await eventually { p.pad.pairing == .failed(.notSecure) })
    }

    // MARK: Uso normal

    @Test func reconnectsWithoutReplayingPerform() async throws {
        let p = await Pair(); defer { p.end() }
        try await p.pairByQR()
        let atPad = Inbox(p.pad), first = Inbox(p.mac)
        let inFlight = UUID(), offline = UUID()
        p.pad.send(.perform(requestID: inFlight, action: .toggleKeepAwake))
        #expect(await eventually { first.performs == [inFlight] })

        await p.restartMac()
        p.pad.send(.perform(requestID: offline, action: .toggleKeepAwake))
        #expect(await eventually { Set(atPad.failures) == [inFlight, offline] })
        let second = Inbox(p.mac)
        await p.show()
        #expect(await eventually { p.pad.status.isConnected && p.mac.status.isConnected })
        let fresh = UUID()
        p.pad.send(.perform(requestID: fresh, action: .toggleKeepAwake))
        #expect(await eventually { !second.performs.isEmpty })
        #expect(second.performs == [fresh])
    }

    /// Depois de o Mac reiniciar, o anúncio antigo pode ficar na rede: aceita a ligação e nunca responde.
    @Test(arguments: [true, false]) func staleAdvertDoesNotHoldUpReconnecting(staleComesFirst: Bool) async throws {
        let p = await Pair { $0.patience = .milliseconds(200) }; defer { p.end() }
        try await p.pairByQR()
        let mute = try NWListener(using: .tcp)
        mute.newConnectionHandler = { $0.start(queue: .main) }
        mute.start(queue: .main); defer { mute.cancel() }
        #expect(await eventually { mute.port.map { $0.rawValue != 0 } ?? false })
        // O mesmo nome da sessão anterior: é o preferido.
        let stale = p.seen(port: mute.port)
        p.pad.found([stale])
        await p.restartMac()
        #expect(await eventually { p.mac.port.map { $0.rawValue != 0 } ?? false })
        if staleComesFirst {
            #expect(await eventually { p.pad.status == .connecting(name: "Test Mac") })
            try await Task.sleep(for: .milliseconds(300))
        }
        p.pad.found([stale, p.seen()])
        #expect(await eventually(.seconds(2)) { p.pad.status.isConnected })
    }

    @Test func repeatedRequestRunsOnce() async throws {
        let p = await Pair(); defer { p.end() }
        try await p.pairByQR()
        let inbox = Inbox(p.mac), id = UUID(), last = UUID()
        for request in [id, id, last] { p.pad.send(.perform(requestID: request, action: .volume(.up))) }
        #expect(await eventually { inbox.performs.contains(last) })
        #expect(inbox.performs == [id, last])
    }

    @Test func forgettingOnTheMacDisconnectsForGood() async throws {
        let p = await Pair(); defer { p.end() }
        try await p.pairByQR()
        p.mac.forget(try p.padIdentity.info(name: "").device)
        #expect(await eventually { p.pad.status == .problem(.notTrusted) })
        #expect(!p.mac.status.isConnected && p.mac.trusted.isEmpty)
        // Uma nova tentativa esbarra na chave, já sem aviso prévio.
        p.pad.connect(p.seen())
        #expect(await eventually { p.pad.status == .connecting(name: "Test Mac") || p.pad.status == .problem(.notTrusted) })
        #expect(await eventually { p.pad.status == .problem(.notTrusted) })
        try await Task.sleep(for: .milliseconds(200))
        #expect(p.pad.status == .problem(.notTrusted))
        // Voltar a emparelhar resolve.
        try await p.pairByQR()
    }

    @Test func differentProtocolVersionIsReported() async throws {
        let p = await Pair(); defer { p.end() }
        let identity = DeviceIdentityStore(secrets: MemoryStore())
        try p.macIdentity.trust(try identity.local().fingerprint, name: "Old")
        let raw = try Raw(port: p.mac.port!, identity: identity)
        #expect(await eventually { raw.ready })
        raw.channel.isAuthorised = true
        var info = try identity.info(name: "Old")
        info.protocolVersion = 99
        raw.channel.send(.hello(info))
        #expect(await eventually { raw.closed == .refused(.versionMismatch) })
        #expect(p.mac.status == .problem(.versionMismatch))
    }

    @Test func deviceCannotClaimAnotherIdentifier() async throws {
        let p = await Pair(); defer { p.end() }
        let identity = DeviceIdentityStore(secrets: MemoryStore()), inbox = Inbox(p.mac)
        try p.macIdentity.trust(try identity.local().fingerprint, name: "Liar")
        let raw = try Raw(port: p.mac.port!, identity: identity)
        #expect(await eventually { raw.ready })
        raw.channel.isAuthorised = true
        raw.channel.send(.hello(PeerInfo(device: UUID(), name: "Liar")))
        #expect(await eventually { raw.closed != nil })
        #expect(inbox.all.isEmpty)
    }

    @Test func silentPeerIsDropped() async throws {
        let p = await Pair { $0.pingEvery = .milliseconds(50); $0.silence = .milliseconds(200) }; defer { p.end() }
        let identity = DeviceIdentityStore(secrets: MemoryStore())
        try p.macIdentity.trust(try identity.local().fingerprint, name: "Quiet")
        let raw = try Raw(port: p.mac.port!, identity: identity)
        #expect(await eventually { raw.ready })
        raw.channel.isAuthorised = true
        raw.channel.send(.hello(try identity.info(name: "Quiet")))
        #expect(await eventually { p.mac.status.isConnected })
        #expect(await eventually { raw.closed != nil && !p.mac.status.isConnected })
    }

    @Test func heartbeatKeepsAQuietConnectionOpen() async throws {
        let p = await Pair { $0.pingEvery = .milliseconds(50); $0.silence = .milliseconds(400) }; defer { p.end() }
        try await p.pairByQR()
        let atPad = Inbox(p.pad)
        try await Task.sleep(for: .seconds(1))
        #expect(p.pad.status.isConnected && p.mac.status.isConnected && atPad.all.isEmpty)
    }

    @Test func largeAssetArrivesWithoutBlockingKeys() async throws {
        let p = await Pair(); defer { p.end() }
        try await p.pairByQR()
        let inbox = Inbox(p.mac), image = randomBytes(3_000_000), key = AssetKey.image(assetID: "x"), id = UUID()
        p.pad.send(.asset(key, image))
        p.pad.send(.perform(requestID: id, action: .volume(.up)))
        #expect(await eventually(.seconds(15)) { inbox.all.contains { if case .asset(key, image) = $0 { true } else { false } } })
        #expect(inbox.performs == [id])
    }

    @Test func onlyTheLatestStateIsKeptWhileSending() async throws {
        let p = await Pair(); defer { p.end() }
        try await p.pairByQR()
        let inbox = Inbox(p.pad)
        for i in 0...200 { var s = MacState(); s.volume = Double(i); p.mac.send(.macState(s)) }
        func volumes() -> [Double] { inbox.all.compactMap { if case .macState(let s) = $0 { s.volume } else { nil } } }
        #expect(await eventually { volumes().last == 200 })
        #expect(volumes().count < 50)
    }

    // MARK: Tramas

    @Test func oversizeFrameClosesTheConnection() async throws {
        let p = await Pair(); defer { p.end() }
        p.mac.beginPairing()
        let raw = try Raw(port: p.mac.port!)
        #expect(await eventually { raw.ready })
        // Antes da autorização o limite é 4 KiB.
        raw.channel.send(.requestQR(name: String(repeating: "a", count: 5000), proof: randomBytes(32)))
        #expect(await eventually { raw.closed != nil })
        #expect(p.mac.pairing?.step == .waiting)
    }

    @Test func readerRefusesBadHeadersAndJoinsPieces() throws {
        var reader = FrameReader()
        let frames = [Frame(kind: .message, body: Data("um".utf8)), Frame(kind: .pairing, body: Data())]
        var got: [Frame] = []
        for byte in frames.map(\.encoded).reduce(Data(), +) {
            reader.append(Data([byte]))
            while let f = try reader.next(limit: 10) { got.append(f) }
        }
        #expect(got == frames)

        for header: [UInt8] in [[1, 2, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF], [1, 2, 0, 0, 0, 0, 0, 11], [2, 2, 0, 0, 0, 0, 0, 1], [1, 9, 0, 0, 0, 0, 0, 1]] {
            var bad = FrameReader()
            bad.append(Data(header))
            #expect(throws: FrameError.self) { try bad.next(limit: 10) }
        }
    }

    // MARK: Identidade

    @Test func identityAndTrustSurviveRelaunch() throws {
        let store = MemoryStore(), first = DeviceIdentityStore(secrets: store), key = randomBytes(32)
        let info = try first.info(name: "A")
        try first.trust(key, name: "Mac")
        let second = DeviceIdentityStore(secrets: store)
        try second.loadTrust()
        #expect(try second.info(name: "A") == info)
        #expect(second.isTrusted(key))
        try second.forget(DeviceIdentityStore.deviceID(for: key))
        let third = DeviceIdentityStore(secrets: store)
        try third.loadTrust()
        #expect(!third.isTrusted(key))
    }

    #if os(macOS) && DEBUG
    @Test func developmentFilesArePrivateAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let info = try DeviceIdentityStore(secrets: DevelopmentFileStore(directory: directory)).info(name: "A")
        #expect(try DeviceIdentityStore(secrets: DevelopmentFileStore(directory: directory)).info(name: "A") == info)
        let mode = try FileManager.default.attributesOfItem(atPath: directory.appending(path: "identity").path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }
    #endif

    @Test func lockedKeychainNeverCreatesANewIdentity() throws {
        let store = MemoryStore()
        let info = try DeviceIdentityStore(secrets: store).info(name: "A")
        store.failsReading = true
        #expect(throws: IdentityError.self) { try DeviceIdentityStore(secrets: store).info(name: "A") }
        store.failsReading = false
        #expect(try DeviceIdentityStore(secrets: store).info(name: "A") == info)
    }

    @Test func pairedDevicesAreListedAndForgottenBeforeStarting() async throws {
        let store = MemoryStore(), key = randomBytes(32)
        try DeviceIdentityStore(secrets: store).trust(key, name: "Paired")
        let mac = MacHost(identity: DeviceIdentityStore(secrets: store), name: "A"), pad = PadClient(identity: DeviceIdentityStore(secrets: store), name: "B")
        #expect(mac.trusted.map(\.name) == ["Paired"] && pad.trusted.map(\.name) == ["Paired"])
        #expect(mac.status == .idle && pad.status == .idle)
        mac.forget(try #require(mac.trusted.first?.id))
        #expect(mac.trusted.isEmpty)
        #expect(PadClient(identity: DeviceIdentityStore(secrets: store), name: "B").trusted.isEmpty)
    }

    @Test func invalidQRAndNames() async {
        let p = await Pair(); defer { p.end() }
        for text in ["", "https://example.com", "PAINEL1:x:AAAA:AAAA"] {
            p.pad.pair(qr: text)
            #expect(p.pad.pairing == .failed(.invalidQR))
        }
        #expect(displayName(" a\nb\u{0} \u{202E}" + String(repeating: "c", count: 99)).count == 64)
        #expect(!displayName("a\u{202E}b").unicodeScalars.contains("\u{202E}"))
    }
}
