import SwiftUI
import PainelModel

/// Cor sRGB com as contas de contraste (WCAG 2.2) e de luminosidade (OKLab).
struct RGB: Hashable, Sendable {
    var r, g, b: Double
    static let white = RGB(r: 1, g: 1, b: 1), black = RGB(r: 0, g: 0, b: 0)

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let v = UInt32(digits, radix: 16) else { return nil }
        self.init(r: Double(v >> 16) / 255, g: Double(v >> 8 & 255) / 255, b: Double(v & 255) / 255)
    }

    var hex: String {
        let v = [r, g, b].map { Int(($0.clamped(0, 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", v[0], v[1], v[2])
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }

    var luminance: Double { 0.2126 * Self.linear(r) + 0.7152 * Self.linear(g) + 0.0722 * Self.linear(b) }

    func contrast(with o: RGB) -> Double {
        let a = luminance, b = o.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Pior contraste sobre todo o gradiente `a` -> `b`.
    func worstContrast(over a: RGB, _ b: RGB) -> Double {
        (0...16).map { contrast(with: a.mixed(b, Double($0) / 16)) }.min()!
    }

    func mixed(_ o: RGB, _ t: Double) -> RGB {
        RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t)
    }

    /// Mesma tonalidade, com a luminosidade OKLab deslocada de `delta`.
    func lightened(by delta: Double) -> RGB {
        let (l, a, b) = oklab
        return RGB(l: (l + delta).clamped(0, 1), a: a, b: b)
    }

    private static func linear(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    private static func gamma(_ x: Double) -> Double { x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055 }

    private var oklab: (Double, Double, Double) {
        let r = Self.linear(r), g = Self.linear(g), b = Self.linear(b)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    private init(l: Double, a: Double, b: Double) {
        let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        self.init(r: Self.gamma(4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z).clamped(0, 1),
                  g: Self.gamma(-1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z).clamped(0, 1),
                  b: Self.gamma(-0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z).clamped(0, 1))
    }
}

/// Intervalo de cores sobre o qual algo é desenhado.
struct Span: Hashable, Sendable {
    var a, b: RGB
    init(_ a: RGB, _ b: RGB) { self.a = a; self.b = b }
}

extension RGB {
    func contrast(over spans: [Span]) -> Double { spans.map { worstContrast(over: $0.a, $0.b) }.min() ?? 21 }

    /// A cor mais próxima desta (só muda a luminosidade) que cumpre `minimum`; senão, a melhor de branco e preto.
    func adjusted(over spans: [Span], minimum: Double) -> RGB {
        if contrast(over: spans) >= minimum { return self }
        for step in 1...100 {
            let d = Double(step) / 100
            let passing = [lightened(by: -d), lightened(by: d)]
                .map { ($0, $0.contrast(over: spans)) }.filter { $0.1 >= minimum }
            if let best = passing.max(by: { $0.1 < $1.1 }) { return best.0 }
        }
        return RGB.white.contrast(over: spans) >= RGB.black.contrast(over: spans) ? .white : .black
    }
}

extension Comparable {
    func clamped(_ lo: Self, _ hi: Self) -> Self { min(max(self, lo), hi) }
}

/// Contraste WCAG entre duas cores "#RRGGBB"; `nil` se alguma for inválida.
public func contrastRatio(_ a: String, _ b: String) -> Double? {
    guard let a = RGB(hex: a), let b = RGB(hex: b) else { return nil }
    return a.contrast(with: b)
}

extension ThemePalette {
    /// Paleta legível: muda só o que falha (texto 4,5:1; contorno sobre o fundo 3:1). Os temas incluídos ficam iguais.
    public func corrected() -> ThemePalette {
        var p = self
        let bg = Self.legible(background, background2), k = Self.legible(key, key2)
        p.background = bg.a.hex; p.background2 = bg.b.hex; p.key = k.a.hex; p.key2 = k.b.hex
        func fix(_ hex: String, _ spans: [Span], _ minimum: Double) -> RGB {
            (RGB(hex: hex) ?? .black).adjusted(over: spans, minimum: minimum)
        }
        // Folga de 0,05 para o arredondamento da cor a 8 bits.
        p.text = fix(text, [k], 4.55).hex
        p.text2 = fix(text2, [k], 4.55).hex
        p.textOnBackground = fix(textOnBackground, [bg], 4.55).hex
        p.border = fix(border, [bg], 3.02).hex
        let accent = fix(accent, [k], 4.55)
        p.accent = accent.hex
        p.onAccent = fix(onAccent, [Span(accent, accent)], 4.55).hex
        return p
    }

    /// Aproxima a segunda cor da primeira até existir um texto legível sobre todo o gradiente.
    private static func legible(_ a: String, _ b: String) -> Span {
        let a = RGB(hex: a) ?? .white
        var b = RGB(hex: b) ?? a
        for _ in 0..<8 {
            let s = [Span(a, b)]
            if max(RGB.white.contrast(over: s), RGB.black.contrast(over: s)) >= 4.6 { return s[0] }
            b = b.mixed(a, 0.4)
        }
        return Span(a, a)
    }
}
