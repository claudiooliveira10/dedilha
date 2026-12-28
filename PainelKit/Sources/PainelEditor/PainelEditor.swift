import Foundation
import Observation
import PainelModel

/// O que o editor precisa de saber de fora: apps e atalhos do Mac, e como ler e guardar imagens.
/// As apps e os atalhos chegam do Mac; vazios enquanto não houver resposta.
@MainActor @Observable public final class MacCatalog {
    public var apps: [MacApp]
    public var shortcuts: [String]
    /// Volta a pedir a lista ao Mac.
    @ObservationIgnored public var refresh: () -> Void
    /// Ícone de app ou imagem do utilizador; `nil` enquanto não existir neste aparelho.
    @ObservationIgnored public var image: (AssetKey) -> Data?
    /// Guarda uma imagem escolhida e devolve o `assetID`. Sem ela, o editor não oferece imagens próprias.
    @ObservationIgnored public var storeImage: ((Data) throws -> String)?
    /// Só no Mac: pede autorização para ler a lista de atalhos.
    @ObservationIgnored public var requestShortcutsAccess: (() -> Void)?

    public init(apps: [MacApp] = [], shortcuts: [String] = [], refresh: @escaping () -> Void = {}, image: @escaping (AssetKey) -> Data? = { _ in nil },
                storeImage: ((Data) throws -> String)? = nil, requestShortcutsAccess: (() -> Void)? = nil) {
        self.apps = apps; self.shortcuts = shortcuts; self.refresh = refresh; self.image = image
        self.storeImage = storeImage; self.requestShortcutsAccess = requestShortcutsAccess
    }
}

/// Aparelho cujo tema se está a escolher.
public enum ThemeTarget: String, Sendable, CaseIterable, Identifiable {
    case pad, mac
    public var id: Self { self }

    static var current: ThemeTarget {
        #if os(macOS)
        .mac
        #else
        .pad
        #endif
    }

    var title: String { self == .pad ? "iPad" : "Mac" }
    var symbol: String { self == .pad ? "ipad.landscape" : "macbook" }
}

/// Texto traduzido deste módulo.
func loc(_ key: String.LocalizationValue) -> String { String(localized: key, bundle: .module) }

extension Appearance {
    /// Seleção em vigor num aparelho. Com os temas ligados, escrever altera os dois.
    subscript(target: ThemeTarget) -> ThemeSelection {
        get { linked || target == .pad ? pad : mac }
        set {
            if linked || target == .pad { pad = newValue }
            if linked || target == .mac { mac = newValue }
        }
    }
}
