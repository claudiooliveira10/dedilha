import Foundation
import Security

/// Onde ficam a chave privada e a lista de aparelhos de confiança.
protocol SecretStore: Sendable {
    /// `nil` só quando não existe; qualquer outra falha é um erro, para nunca trocar de identidade por engano.
    func read(_ account: String) throws -> Data?
    func write(_ data: Data, _ account: String) throws
}

struct KeychainStore: SecretStore {
    let service: String

    private func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
         kSecUseDataProtectionKeychain: true]
    }

    func read(_ account: String) throws -> Data? {
        var q = query(account)
        q[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw IdentityError.keychain(status) }
        return data
    }

    func write(_ data: Data, _ account: String) throws {
        let values: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query(account) as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(account).merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw IdentityError.keychain(status) }
    }
}

#if DEBUG && os(macOS)
/// Só em compilações de desenvolvimento sem perfil da Apple, que não têm acesso ao porta-chaves protegido.
/// Não existe na versão da loja.
struct DevelopmentFileStore: SecretStore {
    let directory: URL

    func read(_ account: String) throws -> Data? {
        let file = directory.appending(path: account)
        return FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
    }

    func write(_ data: Data, _ account: String) throws {
        let files = FileManager.default, file = directory.appending(path: account)
        try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: file, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
#endif

func defaultSecretStore(service: String) -> any SecretStore {
    let keychain = KeychainStore(service: service)
    #if DEBUG && os(macOS)
    // Sem perfil, ler dá só "não existe"; é ao escrever que o porta-chaves recusa.
    do { try keychain.write(Data([1]), "probe") } catch IdentityError.keychain(errSecMissingEntitlement) {
        linkLog.notice("Unsigned development build: identity kept in a file")
        return DevelopmentFileStore(directory: .applicationSupportDirectory.appending(path: "\(service).development"))
    } catch {}
    #endif
    return keychain
}

enum IdentityError: LocalizedError {
    case keychain(OSStatus)
    case security(String)
    case unusable

    init(_ error: Unmanaged<CFError>?) {
        self = error.map { .security(($0.takeRetainedValue() as Error).localizedDescription) } ?? .unusable
    }

    var errorDescription: String? {
        switch self {
        case .keychain(let status):
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? String(status)
            return String(localized: "The keychain is not available: \(reason)", bundle: .module)
        case .security(let reason): return reason
        case .unusable: return String(localized: "This device's secure identity could not be created.", bundle: .module)
        }
    }
}
