import CryptoKit
import Foundation
import Observation
import PainelModel
import Security

/// Um aparelho já emparelhado.
public struct TrustedPeer: Codable, Sendable, Identifiable, Hashable {
    public var id: DeviceID
    public var name: String
    public var lastSeen: Date
}

/// Impressão: SHA-256 da chave pública em formato X9.63.
typealias Fingerprint = Data

struct LocalIdentity {
    let identity: SecIdentity
    let fingerprint: Fingerprint
}

/// A identidade deste aparelho e as chaves em que confia.
@MainActor @Observable public final class DeviceIdentityStore {
    private struct TrustRecord: Codable {
        var peer: TrustedPeer
        var fingerprint: Fingerprint
    }

    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private var cached: LocalIdentity?
    private var records: [TrustRecord]?

    public convenience init(service: String) { self.init(secrets: defaultSecretStore(service: service)) }
    init(secrets: any SecretStore) { self.secrets = secrets }

    /// O identificador deriva da chave, por isso um aparelho não se pode fazer passar por outro.
    public func info(name: String) throws -> PeerInfo {
        PeerInfo(device: Self.deviceID(for: try local().fingerprint), name: name)
    }

    func local() throws -> LocalIdentity {
        if let cached { return cached }
        let key: SecKey
        var error: Unmanaged<CFError>?
        if let saved = try secrets.read("identity") {
            let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClass: kSecAttrKeyClassPrivate]
            guard let restored = SecKeyCreateWithData(saved as CFData, attributes as CFDictionary, &error) else { throw IdentityError(error) }
            key = restored
        } else {
            let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 256]
            guard let created = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
                  let data = SecKeyCopyExternalRepresentation(created, &error) as Data? else { throw IdentityError(error) }
            try secrets.write(data, "identity")
            key = created
        }
        guard let identity = SecIdentityCreate(nil, try Certificate.selfSigned(key), key) else { throw IdentityError.unusable }
        let local = LocalIdentity(identity: identity, fingerprint: Self.fingerprint(ofPublicKey: try Certificate.publicKeyData(of: key)))
        cached = local
        return local
    }

    // MARK: Confiança

    /// Lê a lista guardada; tem de ser chamado antes de aceitar ou iniciar ligações.
    func loadTrust() throws {
        guard records == nil else { return }
        records = try secrets.read("trusted").map { try JSONDecoder().decode([TrustRecord].self, from: $0) } ?? []
    }

    var trusted: [TrustedPeer] { (records ?? []).map(\.peer) }
    func isTrusted(_ fingerprint: Fingerprint) -> Bool { (records ?? []).contains { $0.fingerprint == fingerprint } }

    func trust(_ fingerprint: Fingerprint, name: String) throws {
        try loadTrust()
        var updated = records ?? []
        updated.removeAll { $0.fingerprint == fingerprint }
        updated.append(.init(peer: .init(id: Self.deviceID(for: fingerprint), name: name, lastSeen: .now), fingerprint: fingerprint))
        try secrets.write(JSONEncoder().encode(updated), "trusted")
        records = updated
    }

    /// Deixa de confiar já, mesmo que a gravação falhe; o erro avisa que pode voltar após reiniciar.
    func forget(_ id: DeviceID) throws {
        try loadTrust()
        records?.removeAll { $0.peer.id == id }
        try secrets.write(JSONEncoder().encode(records ?? []), "trusted")
    }

    nonisolated static func fingerprint(ofPublicKey data: Data) -> Fingerprint { Data(SHA256.hash(data: data)) }

    nonisolated static func deviceID(for fingerprint: Fingerprint) -> DeviceID {
        let b = [UInt8](fingerprint.prefix(16))
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}
