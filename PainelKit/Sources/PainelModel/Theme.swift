// Tema como dados: os valores em texto coincidem com themes.json.
import Foundation

public enum KeyShape: String, Codable, Sendable, CaseIterable {
    case arco, bilhete, capsula, chanfro, circulo, continuo, folha, hexagono, octogono, onda, recto, separador, suave, trapezio
}

public enum SurfaceMaterial: String, Codable, Sendable, CaseIterable {
    case areia, borracha, cera, ceramica, contorno, couro, esmalte, gelo, madeira, mate, metal, pedra, tecido, tinta, veludo, vidro
}

public enum BackgroundPattern: String, Codable, Sendable, CaseIterable {
    case arcos, azulejo, circuito, codigo, curvas, dados, emblema, escamas, estrelas, favos, folhagem, gotas, gradiente, grao, labirinto, liso, luzes, malha, ondas, pixeis, quadricula, riscas, terrazzo, trama, triangulos, veios, vitral, xadrez
}

public enum BorderStyle: String, Codable, Sendable, CaseIterable {
    case base, bisel, brilho, cantos, dupla, fina, grossa, nenhuma, pesponto
}

public enum DepthStyle: String, Codable, Sendable, CaseIterable {
    case brilho_int, extrusao, flutua, plano, rebaixo, sombra_dura, sombra_suave
}

public enum TypeStyle: String, Codable, Sendable, CaseIterable {
    case mono, redonda, redonda_negra, serifa, serifa_italica, sf, sf_condensada, sf_larga, sf_negra, sf_versais
}

public enum PressMotion: String, Codable, Sendable, CaseIterable {
    case acende, achata, afunda, carimba, desliza, encolhe, inclina, inverte, ondula, respira, salta
}

public enum KeySound: String, Codable, Sendable, CaseIterable {
    case agua, areia, borracha, ceramica, corda, madeira, metal, mudo, pedra, sino, sopro, tecido, tique, vidro
}

public enum HapticStyle: String, Codable, Sendable, CaseIterable {
    case forte, leve, macia, media, nenhuma, rigida
}

public enum WidgetFace: String, Codable, Sendable, CaseIterable {
    case ampulheta, analogico, anel, arco, barra, blocos, digital, nivel, onda, orbita, palavras, petalas, regua
}

public enum ThemeCharacter: String, Codable, Sendable { case claro, escuro }

/// Cores sRGB em "#RRGGBB".
public struct ThemePalette: Codable, Sendable, Hashable {
    public var background: String
    public var background2: String
    public var key: String
    public var key2: String
    public var border: String
    public var text: String
    public var text2: String
    public var accent: String
    public var onAccent: String
    public var textOnBackground: String
    enum CodingKeys: String, CodingKey {
        case background = "fundo"
        case background2 = "fundo2"
        case key = "tecla"
        case key2 = "tecla2"
        case border = "borda"
        case text = "texto"
        case text2 = "texto2"
        case accent = "acento"
        case onAccent = "sobreAcento"
        case textOnBackground = "textoFundo"
    }
}

public struct Theme: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var family: String
    public var character: ThemeCharacter
    public var palette: ThemePalette
    public var shape: KeyShape
    public var material: SurfaceMaterial
    public var pattern: BackgroundPattern
    public var border: BorderStyle
    public var depth: DepthStyle
    public var type: TypeStyle
    public var motion: PressMotion
    public var sound: KeySound
    public var haptic: HapticStyle
    public var widgetFace: WidgetFace
    /// Tema de carácter oposto, usado quando se segue o aspeto do sistema.
    public var partnerID: String?

    enum CodingKeys: String, CodingKey {
        case id, name = "nome", family = "familia", character = "carater", palette = "cores"
        case shape = "forma"
        case material
        case pattern = "padrao"
        case border = "borda"
        case depth = "profundidade"
        case type = "tipo"
        case motion = "movimento"
        case sound = "som"
        case haptic = "haptica"
        case widgetFace = "widget"
        case partnerID = "par"
    }
}
