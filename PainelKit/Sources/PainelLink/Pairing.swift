import CryptoKit
import Foundation
import PainelModel
import Security

/// Mensagens trocadas antes de haver confiança. Viajam num tipo de trama próprio, separado de `LinkMessage`.
enum PairMessage: Codable, Sendable {
    case requestQR(name: String, proof: Data)
    case requestCode(name: String)
    case commitment(Data)
    case padNonce(Data)
    case reveal(Data)
    /// O utilizador confirmou no iPad que os algarismos são iguais.
    case confirmed
    /// O Mac guardou a chave do iPad.
    case accepted
    case refused(Refusal)
}

enum Refusal: String, Codable, Sendable {
    case expired, wrongProof, methodNotAllowed, busy, rejected, notTrusted, versionMismatch, couldNotSave
}

/// Porque falhou um emparelhamento.
public enum PairingFailure: Sendable, Equatable {
    case invalidQR, expired, rejected, macNotFound, methodNotAllowed, busy
    /// O outro lado não provou ser quem diz; pode haver alguém no meio.
    case notSecure
    case connectionLost, couldNotSave
    case localNetworkDenied

    init(_ refusal: Refusal) {
        self = switch refusal {
        case .expired, .notTrusted: .expired
        case .wrongProof: .notSecure
        case .methodNotAllowed: .methodNotAllowed
        case .busy: .busy
        case .rejected: .rejected
        case .versionMismatch: .connectionLost
        case .couldNotSave: .couldNotSave
        }
    }
}

public enum PairingMethod: Sendable, Equatable {
    /// O iPad lê um código QR no ecrã do Mac.
    case qr
    /// O utilizador compara seis algarismos nos dois ecrãs.
    case code
}

/// Janela de emparelhamento aberta no Mac.
public struct HostPairing: Sendable, Equatable {
    public enum Step: Sendable, Equatable {
        case waiting
        /// O iPad leu o QR: perguntar se pode controlar este Mac (`approve`/`reject`).
        case askToAllow(name: String)
        /// Mostrar os algarismos e perguntar se são iguais (`approve`/`reject`).
        case compare(name: String, code: String)
        /// Confirmado no Mac; falta confirmar no iPad.
        case waitingForPad(name: String)
        case failed(PairingFailure)
    }
    public let method: PairingMethod
    /// Texto a desenhar no código QR; `nil` no método dos algarismos.
    public let qr: String?
    public internal(set) var expiresAt: Date
    public internal(set) var step: Step
}

/// Emparelhamento em curso no iPad.
public enum PadPairing: Sendable, Equatable {
    case findingMac
    case connecting(name: String)
    /// Falta carregar em Permitir no Mac.
    case waitingForApproval(name: String)
    /// Mostrar os algarismos e perguntar se são iguais (`confirmCode`/`cancelPairing`).
    case compare(name: String, code: String)
    case failed(PairingFailure)
}

struct QRPayload: Equatable {
    var instance: String
    var fingerprint: Fingerprint
    var secret: Data

    var text: String { ["PAINEL1", instance, fingerprint.base64EncodedString(), secret.base64EncodedString()].joined(separator: ":") }

    init(instance: String, fingerprint: Fingerprint, secret: Data) {
        self.instance = instance; self.fingerprint = fingerprint; self.secret = secret
    }

    init?(text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard text.utf8.count < 256, parts.count == 4, parts[0] == "PAINEL1", !parts[1].isEmpty,
              let fingerprint = Data(base64Encoded: parts[2]), fingerprint.count == 32,
              let secret = Data(base64Encoded: parts[3]), secret.count == 16 else { return nil }
        self.init(instance: parts[1], fingerprint: fingerprint, secret: secret)
    }
}

/// Dados que prendem o emparelhamento a uma sessão TLS e às duas chaves. Todos têm 32 bytes.
struct PairingContext {
    var mac: Fingerprint
    var pad: Fingerprint
    var exporter: Data

    private var proofInput: Data { Data("emparelhar-v1".utf8) + exporter + mac + pad }

    func proof(secret: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: proofInput, using: SymmetricKey(data: secret)))
    }

    /// Comparação em tempo constante.
    func isValid(proof: Data, secret: Data) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: proofInput, using: SymmetricKey(data: secret))
    }

    func commitment(macNonce: Data) -> Data {
        Data(SHA256.hash(data: Data("compromisso-v1".utf8) + mac + pad + macNonce))
    }

    func code(macNonce: Data, padNonce: Data) -> String {
        let digest = HMAC<SHA256>.authenticationCode(for: Data("comparar-v1".utf8) + mac + pad + exporter,
                                                     using: SymmetricKey(data: macNonce + padNonce))
        let number = digest.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) } % 1_000_000
        let digits = String(number)
        return String(repeating: "0", count: 6 - digits.count) + digits
    }
}

func randomBytes(_ count: Int) -> Data {
    SymmetricKey(size: .init(bitCount: count * 8)).withUnsafeBytes { Data($0) }
}

/// Nome vindo da rede: uma linha, sem caracteres de controlo, com tamanho limitado.
func displayName(_ raw: String) -> String {
    let invisible = CharacterSet.controlCharacters.union(.newlines).union(.illegalCharacters)
    let clean = String(String.UnicodeScalarView(raw.unicodeScalars.filter { !invisible.contains($0) }))
    return String(clean.trimmingCharacters(in: .whitespaces).prefix(64))
}
