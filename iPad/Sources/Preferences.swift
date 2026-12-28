import Foundation
import Observation

/// Escolhas só deste iPad; o que é do painel vive no `DeckStore`.
@MainActor @Observable final class Preferences {
    enum KeepAwake: String, CaseIterable, Identifiable {
        case never, whileConnected, always
        var id: Self { self }
    }

    var sawWelcome: Bool { didSet { defaults.set(sawWelcome, forKey: "sawWelcome") } }
    /// Só depois de o utilizador querer um Mac se procura na rede, e só então o sistema pede autorização.
    var usesMac: Bool { didSet { defaults.set(usesMac, forKey: "usesMac") } }
    var keepAwake: KeepAwake { didSet { defaults.set(keepAwake.rawValue, forKey: "keepAwake") } }
    /// Minutos sem toques até escurecer; 0 = nunca.
    var dimAfter: Int { didSet { defaults.set(dimAfter, forKey: "dimAfter") } }
    var followsFrontApp: Bool { didSet { defaults.set(followsFrontApp, forKey: "followsFrontApp") } }
    var lastPage: UUID? { didSet { defaults.set(lastPage?.uuidString, forKey: "lastPage") } }

    /// Macs cujo painel já se juntou ao deste iPad; `nil` até à primeira vez que esta versão corre.
    var joinedMacs: Set<UUID>? { didSet { defaults.set(joinedMacs?.map(\.uuidString), forKey: "joinedMacs") } }

    static let dimChoices = [0, 1, 5, 15, 30]

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sawWelcome = defaults.bool(forKey: "sawWelcome")
        usesMac = defaults.bool(forKey: "usesMac")
        keepAwake = defaults.string(forKey: "keepAwake").flatMap(KeepAwake.init) ?? .whileConnected
        dimAfter = defaults.integer(forKey: "dimAfter")
        followsFrontApp = defaults.object(forKey: "followsFrontApp") as? Bool ?? true
        joinedMacs = defaults.stringArray(forKey: "joinedMacs").map { Set($0.compactMap(UUID.init)) }
        lastPage = defaults.string(forKey: "lastPage").flatMap(UUID.init)
    }
}
