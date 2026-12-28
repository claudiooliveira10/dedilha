import Foundation
import Security

/// Certificado X.509 autoassinado mínimo. A confiança vem da chave fixada, nunca do conteúdo do certificado.
enum Certificate {
    static func selfSigned(_ key: SecKey) throws -> SecCertificate {
        let publicKey = try publicKeyData(of: key)
        let ecdsaSHA256 = seq(Data([0x06, 8, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 4, 3, 2]))
        let keyInfo = seq(seq(Data([0x06, 7, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 2, 1]),
                              Data([0x06, 8, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 3, 1, 7])),
                          der(3, Data([0]) + publicKey))
        let name = seq(der(0x31, seq(Data([0x06, 3, 0x55, 4, 3]), der(0x0C, Data("peer".utf8)))))
        let validity = seq(der(0x17, Data("250101000000Z".utf8)), der(0x17, Data("491231235959Z".utf8)))
        var serial = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        serial[0] = (serial[0] & 0x7F) | 1
        let body = seq(der(0xA0, Data([2, 1, 2])), der(2, serial), ecdsaSHA256, name, validity, name, keyInfo)

        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(key, .ecdsaSignatureMessageX962SHA256, body as CFData, &error) as Data? else {
            throw IdentityError(error)
        }
        guard let certificate = SecCertificateCreateWithData(nil, seq(body, ecdsaSHA256, der(3, Data([0]) + signature)) as CFData) else {
            throw IdentityError.unusable
        }
        return certificate
    }

    static func publicKeyData(of privateKey: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCopyPublicKey(privateKey), let data = SecKeyCopyExternalRepresentation(key, &error) as Data? else {
            throw IdentityError(error)
        }
        return data
    }

    private static func der(_ tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        let n = content.count
        if n < 128 { out.append(UInt8(n)) }
        else if n < 256 { out.append(contentsOf: [0x81, UInt8(n)]) }
        else { out.append(contentsOf: [0x82, UInt8(n >> 8), UInt8(n & 255)]) }
        return out + content
    }

    private static func seq(_ parts: Data...) -> Data { der(0x30, parts.reduce(Data(), +)) }
}
