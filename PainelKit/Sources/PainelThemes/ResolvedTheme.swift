import SwiftUI
import PainelModel

/// Estado passageiro de uma tecla. Mostra-se sempre com símbolo, nunca só com cor.
public enum KeyStatus: Sendable, Hashable, CaseIterable { case normal, running, done, warning, failed }

/// Cores do conteúdo de uma tecla ou widget, no estado em que está. Ler com `@Environment(\.keyInk)`.
/// Usar sempre estas cores no conteúdo: num `Text`, o `.secondary` do SwiftUI dilui o texto em vez de usar `secondary`.
public struct KeyInk: Equatable, Sendable {
    public let primary: Color
    public let secondary: Color
    /// Ícones, ponteiros, progresso e valores em destaque. Também serve para texto.
    public let accent: Color
    /// Texto sobre uma área pintada com `accent`.
    public let onAccent: Color
    /// Trilhos e divisórias discretas.
    public let track: Color
    public let ok: Color
    public let warning: Color
    public let error: Color
}

/// Tema pronto a desenhar: escolha do utilizador, ajustes e acessibilidade já aplicados.
public struct ResolvedTheme: Equatable, Sendable {
    /// Tema com os ajustes aplicados e a paleta corrigida.
    public let theme: Theme
    public let increasedContrast: Bool
    public let background: Color
    public let background2: Color
    /// A única cor permitida para texto escrito diretamente no fundo do painel.
    public let textOnBackground: Color
    public let border: Color
    /// Tinta das teclas em repouso.
    public let ink: KeyInk
    /// Espaço entre teclas, em pontos.
    public let spacing: CGFloat
    /// Aspeto do fundo, para `.environment(\.colorScheme, ...)` em conteúdos de sistema dentro do painel.
    public let backgroundScheme: ColorScheme

    let base: KeyColors
    let on: KeyColors
    let bg: RGB, bg2: RGB
    /// Extremo mais marcado que os motivos do fundo podem usar sem prejudicar `textOnBackground`.
    let motif: RGB

    init(theme source: Theme, overrides o: ThemeOverrides, increasedContrast: Bool) {
        var t = source
        if let v = o.accent, RGB(hex: v) != nil {
            t.palette.accent = v
            t.palette.onAccent = "#FFFFFF"
        }
        if let v = o.shape { t.shape = v }
        if let v = o.type { t.type = v }
        if let v = o.motion { t.motion = v }
        if let v = o.sound { t.sound = v }
        t.palette = t.palette.corrected()
        let p = t.palette
        func c(_ hex: String) -> RGB { RGB(hex: hex)! } // a paleta corrigida só tem cores válidas
        theme = t
        self.increasedContrast = increasedContrast
        bg = c(p.background); bg2 = c(p.background2)
        let under = Span(bg, bg2), text = c(p.text), bgText = c(p.textOnBackground), border = c(p.border)
        var m = bg2
        for step in 1...60 {
            let next = bg2.mixed(border, Double(step) / 100)
            guard bgText.contrast(with: next) >= 4.6 else { break }
            m = next
        }
        base = KeyColors(fill: c(p.key), fill2: c(p.key2), text: text, text2: c(p.text2), accent: c(p.accent),
                         onAccent: c(p.onAccent), border: border, glow: c(p.accent), under: under, motif: m, strong: increasedContrast)
        // Se nem assim o contorno se distinguir do desenho do fundo, suaviza-se o desenho.
        if increasedContrast {
            for step in stride(from: 1.0, through: 0, by: -0.05) where base.border.contrast(with: m) < 3 { m = bg2.mixed(m, step) }
        }
        motif = m
        on = KeyColors(painted: c(p.accent), preferred: [c(p.onAccent)], border: border, glow: c(p.accent), under: under, motif: m, strong: increasedContrast)
        background = bg.color; background2 = bg2.color
        textOnBackground = bgText.color
        self.border = base.border.color
        ink = base.ink
        spacing = 14 * o.spacing.clamped(0.5, 2)
        backgroundScheme = bg.luminance < 0.18 ? .dark : .light
    }

    /// Cores de uma tecla pintada pelo utilizador; valor inválido = cor do tema.
    func colors(tint: String?, isOn: Bool) -> KeyColors {
        if isOn { return on }
        guard let tint = tint.flatMap(RGB.init(hex:)) else { return base }
        return KeyColors(painted: tint, preferred: [base.text, base.fill], border: tint.mixed(base.text, 0.35), glow: tint,
                         under: Span(bg, bg2), motif: motif, strong: increasedContrast)
    }

    // MARK: Letra

    /// Letra do tema com Dynamic Type.
    public func font(_ style: Font.TextStyle) -> Font {
        styled(.system(style, design: design, weight: weight))
    }

    /// Letra do tema em tamanho fixo, para algarismos grandes ajustados ao espaço. `isValue`: sem itálico nem versaletes.
    public func font(size: CGFloat, isValue: Bool = false) -> Font {
        styled(.system(size: size, weight: weight, design: design), isValue: isValue)
    }

    private var design: Font.Design {
        switch theme.type {
        case .mono: .monospaced
        case .redonda, .redonda_negra: .rounded
        case .serifa, .serifa_italica: .serif
        case .sf, .sf_condensada, .sf_larga, .sf_negra, .sf_versais: .default
        }
    }

    private var weight: Font.Weight {
        switch theme.type {
        case .sf_negra, .redonda_negra: .heavy
        case .sf_condensada, .sf_larga, .redonda, .sf_versais: .semibold
        case .mono, .serifa, .serifa_italica, .sf: .medium
        }
    }

    private func styled(_ f: Font, isValue: Bool = false) -> Font {
        let f = f.monospacedDigit()
        switch theme.type {
        case .sf_condensada: return f.width(.condensed)
        case .sf_larga: return f.width(.expanded)
        case .sf_versais: return isValue ? f : f.smallCaps()
        case .serifa_italica: return isValue ? f : f.italic()
        default: return f
        }
    }
}

/// Cores de uma superfície. `lo` e `hi` são os extremos que as texturas podem usar: o texto cumpre 4,5:1 em ambos.
struct KeyColors: Hashable, Sendable {
    var fill, fill2, lo, hi, text, text2, accent, onAccent, border, glow: RGB
    /// Segunda linha do contorno com Aumentar Contraste, quando nenhuma cor contrasta com o fundo e com a tecla ao mesmo tempo.
    var innerLine: RGB
    var ok, warning, error: RGB
    var isDark: Bool

    init(fill: RGB, fill2: RGB, text: RGB, text2: RGB, accent: RGB, onAccent: RGB, border: RGB, glow: RGB, under: Span, motif: RGB, strong: Bool) {
        self.fill = fill; self.fill2 = fill2; self.text = text; self.accent = accent; self.onAccent = onAccent; self.glow = glow
        self.text2 = strong ? text : text2
        isDark = text.luminance > fill.luminance
        let own = Span(fill, fill2)
        if strong {
            // De preferência, o contorno distingue-se também do desenho do fundo.
            let drawn = [under, Span(under.b, motif), own], ideal = border.adjusted(over: drawn, minimum: 3)
            let shared = ideal.contrast(over: drawn) >= 3 ? ideal : border.adjusted(over: [under, own], minimum: 3)
            let works = shared.contrast(over: [under, own]) >= 3
            self.border = works ? shared : border.adjusted(over: [under], minimum: 3)
            innerLine = works ? shared : border.adjusted(over: [own], minimum: 3)
        } else {
            self.border = border; innerLine = border
        }
        let inks = [text, text2, accent]
        func extreme(_ from: RGB, _ sign: Double, _ limit: Int) -> RGB {
            var last = from
            for step in 1...limit {
                let next = from.lightened(by: sign * Double(step) / 100)
                guard inks.allSatisfy({ $0.contrast(with: next) >= 4.5 }) else { break }
                last = next
            }
            return last
        }
        let (darker, lighter) = fill.luminance < fill2.luminance ? (fill, fill2) : (fill2, fill)
        lo = extreme(darker, -1, isDark ? 10 : 9)
        hi = extreme(lighter, 1, isDark ? 9 : 12)
        let span = [Span(lo, hi)]
        let states = isDark ? ("#7BE3A6", "#FFD27A", "#FFC2BA") : ("#0B6B3A", "#7A4B00", "#A81E1E")
        func state(_ hex: String) -> RGB { RGB(hex: hex)!.adjusted(over: span, minimum: 4.5) }
        ok = state(states.0); warning = state(states.1); error = state(states.2)
    }

    /// Superfície de cor livre (tecla pintada ou ligada): escolhe a tinta que se lê melhor.
    init(painted fill: RGB, preferred: [RGB], border: RGB, glow: RGB, under: Span, motif: RGB, strong: Bool) {
        let own = [Span(fill, fill)]
        let text = preferred.first { $0.contrast(with: fill) >= 4.5 }
            ?? (RGB.white.contrast(over: own) >= RGB.black.contrast(over: own) ? .white : .black)
        // O gradiente afasta-se sempre da tinta, por isso só melhora o contraste.
        let fill2 = fill.lightened(by: text.luminance > fill.luminance ? -0.06 : 0.06)
        let soft = text.mixed(fill, 0.15)
        self.init(fill: fill, fill2: fill2, text: text, text2: soft.worstContrast(over: fill, fill2) >= 4.5 ? soft : text,
                  accent: text, onAccent: fill, border: border, glow: glow, under: under, motif: motif, strong: strong)
        ok = text; warning = text; error = text
    }

    /// Tecla e conteúdo trocam de cor: TODO o conteúdo passa à cor da tecla.
    var inverted: KeyColors {
        var c = self
        c.fill = text; c.fill2 = text; c.lo = text; c.hi = text
        c.text = fill; c.text2 = fill; c.accent = fill; c.onAccent = text
        c.ok = fill; c.warning = fill; c.error = fill
        c.isDark.toggle()
        return c
    }

    /// Movimento `acende`: todo o conteúdo passa a acento.
    var lit: KeyColors {
        var c = self
        c.text = accent; c.text2 = accent; c.border = accent
        return c
    }

    var ink: KeyInk {
        KeyInk(primary: text.color, secondary: text2.color, accent: accent.color, onAccent: onAccent.color,
               track: text2.color.opacity(0.28), ok: ok.color, warning: warning.color, error: error.color)
    }
}

/// Aplica a escolha do utilizador. Com `followsSystem`, usa o tema parceiro quando o sistema tem o aspeto oposto.
public func resolveTheme(_ s: ThemeSelection, custom: [CustomTheme], scheme: ColorScheme, increasedContrast: Bool) -> ResolvedTheme {
    func find(_ id: String) -> Theme? {
        ThemeCatalog.shared.theme(id: id) ?? custom.first { $0.id.uuidString == id }?.theme
    }
    var theme = find(s.themeID) ?? ThemeCatalog.shared.theme(id: ThemeCatalog.defaultThemeID)!
    let wanted: ThemeCharacter = scheme == .dark ? .escuro : .claro
    if s.followsSystem, theme.character != wanted, let partner = theme.partnerID.flatMap(find) { theme = partner }
    return ResolvedTheme(theme: theme, overrides: s.overrides, increasedContrast: increasedContrast)
}

extension ResolvedTheme {
    static let fallback = resolveTheme(ThemeSelection(themeID: ThemeCatalog.defaultThemeID), custom: [], scheme: .light, increasedContrast: false)
}

extension EnvironmentValues {
    @Entry public var panelTheme: ResolvedTheme = .fallback
    /// Definido por `KeyButtonStyle` e `TileSurface`; fora deles, a tinta do tema por omissão.
    @Entry public var keyInk: KeyInk = ResolvedTheme.fallback.ink
}

/// Texto escrito diretamente no fundo do painel (nome da página, avisos): cor própria e uma auréola que o separa do motivo.
public struct PanelCaption: ViewModifier {
    @Environment(\.panelTheme) private var theme
    public init() {}
    public func body(content: Content) -> some View {
        content
            .foregroundStyle(theme.textOnBackground)
            .shadow(color: theme.background, radius: 1).shadow(color: theme.background, radius: 3).shadow(color: theme.background, radius: 5)
    }
}
