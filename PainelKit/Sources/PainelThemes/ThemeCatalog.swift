import Foundation
import PainelModel

public struct ThemeFamily: Sendable, Hashable, Identifiable {
    /// Igual a `Theme.family`.
    public let id: String
    public let title: String
    public let idea: String
}

/// Os temas incluídos na app, todos disponíveis desde o início.
public struct ThemeCatalog: Sendable {
    public static let shared = ThemeCatalog()
    /// Tema usado quando o escolhido já não existe.
    public static let defaultThemeID = "azulejo"

    public let themes: [Theme]
    public let families: [ThemeFamily]
    private let byID: [String: Theme]

    private struct File: Decodable {
        struct Family: Decodable { let nome, ideia: String }
        let familias: [Family]
        let temas: [Theme]
    }

    init() {
        guard let url = Bundle.module.url(forResource: "themes", withExtension: "json"),
              let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data)
        else { preconditionFailure("themes.json em falta ou inválido no pacote") }
        themes = file.temas
        byID = Dictionary(uniqueKeysWithValues: file.temas.map { ($0.id, $0) })
        families = file.familias.map {
            ThemeFamily(id: $0.nome, title: localized("family.\($0.nome)", $0.nome), idea: localized("family.idea.\($0.nome)", $0.ideia))
        }
    }

    public func theme(id: String) -> Theme? { byID[id] }
    public func themes(in family: ThemeFamily) -> [Theme] { themes.filter { $0.family == family.id } }
}

extension Theme {
    /// Nome a mostrar: traduzido nos temas incluídos, tal como escrito nos do utilizador.
    public var displayName: String { localized("theme.\(id)", name) }
}

func localized(_ key: String, _ fallback: String) -> String {
    Bundle.module.localizedString(forKey: key, value: fallback, table: nil)
}
