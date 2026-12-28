import Foundation

extension LinkProblem {
    /// O que aconteceu.
    public var title: String {
        switch self {
        case .localNetworkDenied: String(localized: "No access to the local network", bundle: .module)
        case .macNotFound: String(localized: "Mac not found", bundle: .module)
        case .notTrusted: String(localized: "Not paired", bundle: .module)
        case .versionMismatch: String(localized: "Different versions", bundle: .module)
        case .network: String(localized: "Connection problem", bundle: .module)
        }
    }

    /// O que fazer.
    public var advice: String {
        switch self {
        case .localNetworkDenied: String(localized: "Allow local network access for this app in Settings, under Privacy & Security.", bundle: .module)
        case .macNotFound: String(localized: "Open the app on the Mac and check that both devices are on the same network.", bundle: .module)
        case .notTrusted: String(localized: "Pair this iPad with the Mac again.", bundle: .module)
        case .versionMismatch: String(localized: "Update the app on both devices.", bundle: .module)
        case .network(let reason): reason
        }
    }
}

extension PairingFailure {
    /// O que aconteceu e o que fazer.
    public var message: String {
        switch self {
        case .invalidQR: String(localized: "This is not a pairing code from the Mac app.", bundle: .module)
        case .expired: String(localized: "This code is no longer valid. Create a new one on the Mac.", bundle: .module)
        case .rejected: String(localized: "Pairing was cancelled on the Mac.", bundle: .module)
        case .macNotFound: LinkProblem.macNotFound.advice
        case .methodNotAllowed: String(localized: "Choose this pairing method on the Mac first.", bundle: .module)
        case .busy: String(localized: "The Mac is already pairing with another device.", bundle: .module)
        case .notSecure: String(localized: "The other device could not be verified, so nothing was paired. Try again on a network you trust.", bundle: .module)
        case .connectionLost: String(localized: "The connection was lost before pairing finished. Try again.", bundle: .module)
        case .couldNotSave: String(localized: "The pairing could not be saved securely. Restart the app and try again.", bundle: .module)
        case .localNetworkDenied: LinkProblem.localNetworkDenied.advice
        }
    }
}
