import PainelModel
import PainelThemes
import SwiftUI

/// O que um widget tem para mostrar, sem saber como o tema o desenha.
struct Reading: Equatable {
    var value: String
    /// Nome do que se mede; sai de cena primeiro quando falta espaço.
    var caption: String?
    var detail: String?
    /// Valor por extenso, para o mostrador de palavras.
    var words: String?
    /// 0 a 1; `nil` = não há escala a desenhar.
    var level: Double?
    var countsDown = false
    var hands: ClockHands?
    /// Símbolo junto do nome.
    var symbol: String?
    /// Nome curto, para quando o completo não cabe.
    var short: String?

    var spoken: String { [value, detail].compactMap(\.self).joined(separator: ", ") }
}

extension DynamicTypeSize {
    /// Quanto cresce o texto pequeno dos widgets. Tem teto: a peça não muda de tamanho.
    var widgetScale: CGFloat {
        switch self {
        case ...DynamicTypeSize.large: 1
        case .xLarge: 1.12
        case .xxLarge: 1.24
        case .xxxLarge: 1.36
        case .accessibility1: 1.55
        default: 1.7
        }
    }

    /// `size` ampliado, sem passar de `limit` nem ficar abaixo do original.
    func enlarge(_ size: CGFloat, upTo limit: CGFloat) -> CGFloat { max(size, min(size * widgetScale, limit)) }
}

/// Compõe texto e desenho conforme o mostrador do tema e o espaço disponível.
struct Dial: View {
    let reading: Reading
    let face: WidgetFace
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { g in
            content(g.size).frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.caption ?? "")
        .accessibilityValue(reading.spoken)
    }

    @ViewBuilder private func content(_ s: CGSize) -> some View {
        let isWide = s.width > s.height * 1.7
        switch reading.level == nil ? FaceLayout.none : face.layout {
        case .around:
            if isWide {
                HStack(spacing: s.height * 0.14) {
                    art.frame(width: s.height, height: s.height)
                    ReadingText(reading: reading, face: face, alignment: .leading)
                }
            } else {
                let showsCaption = reading.caption != nil && s.height > 56
                let caption = showsCaption ? captionHeight(s) : 0
                let side = min(s.width, s.height - caption * 1.15)
                VStack(spacing: caption * 0.15) {
                    ZStack {
                        art
                        ReadingText(reading: without(caption: true, detail: side < 150), face: face)
                            .frame(width: side * (face == .petalas ? 0.52 : 0.58), height: side * 0.42)
                    }
                    .frame(width: side, height: side)
                    if showsCaption { CaptionText(reading: reading, size: caption * 0.8).frame(height: caption) }
                }
            }
        case .picture:
            if isWide {
                HStack(spacing: s.height * 0.14) {
                    art.frame(width: s.height, height: s.height)
                    ReadingText(reading: reading, face: face, alignment: .leading)
                }
            } else {
                VStack(spacing: s.height * 0.02) {
                    art
                    ReadingText(reading: without(caption: true, detail: s.height < 150), face: face).frame(height: s.height * (reading.caption == nil ? 0.3 : 0.24))
                    if reading.caption != nil { CaptionText(reading: reading, size: captionHeight(s) * 0.8) }
                }
            }
        case .strip(let part):
            VStack(alignment: .leading, spacing: s.height * 0.06) {
                ReadingText(reading: reading, face: face, alignment: .leading)
                art.frame(height: max(3, min(s.height * part, 90)))
            }
        case .column:
            HStack(spacing: s.width * 0.07) {
                art.frame(width: min(s.width * 0.3, s.height * 0.6))
                ReadingText(reading: reading, face: face, alignment: .leading)
            }
        case .none:
            ReadingText(reading: reading, face: face)
        }
    }

    private var art: some View {
        FaceArt(face: face, value: reading.level ?? 0, countsDown: reading.countsDown, hands: reading.hands)
    }

    private func captionHeight(_ s: CGSize) -> CGFloat { typeSize.enlarge(min(max(s.height * 0.13, 14), 24), upTo: s.height * 0.2) }

    private func without(caption: Bool, detail: Bool) -> Reading {
        var r = reading
        if caption { r.caption = nil }
        if detail { r.detail = nil }
        return r
    }
}

struct CaptionText: View {
    let reading: Reading
    let size: CGFloat
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(size)
            row(size * 0.78)
            row(size / typeSize.widgetScale * 0.78)
            // Sem espaço, sai primeiro o símbolo, depois vem o nome curto; só no fim fica o símbolo sozinho.
            if reading.symbol != nil { row(size * 0.78, showsSymbol: false) }
            if let short = reading.short { row(size * 0.78, name: short) }
            if let symbol = reading.symbol { Image(systemName: symbol).font(.system(size: size)).foregroundStyle(ink.accent) } else { row(size * 0.78) }
        }
        .foregroundStyle(ink.secondary)
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func row(_ size: CGFloat, name: String? = nil, showsSymbol: Bool = true) -> some View {
        HStack(spacing: size * 0.3) {
            if showsSymbol, let symbol = reading.symbol { Image(systemName: symbol).foregroundStyle(ink.accent) }
            if let caption = name ?? reading.caption { Text(caption) }
        }
        .font(theme.font(size: size))
    }
}

/// Nome, valor e pormenor, com o valor tão grande quanto couber.
struct ReadingText: View {
    let reading: Reading
    let face: WidgetFace
    var alignment: HorizontalAlignment = .center
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { g in
            if alignment == .leading, reading.caption != nil, g.size.height <= 44, g.size.width > g.size.height * 2.5 {
                beside(g.size)
            } else {
                stacked(g.size)
            }
        }
    }

    /// Largo mas baixo: o nome e o pormenor ficam ao lado do valor.
    private func beside(_ s: CGSize) -> some View {
        let small = min(max(s.height * 0.34, 9), 14)
        return HStack(spacing: small * 0.8) {
            value(CGSize(width: s.width * 0.6, height: s.height)).frame(maxWidth: s.width * 0.6, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 0) {
                CaptionText(reading: reading, size: small)
                if s.height > small * 2.5, let detail = reading.detail { Text(detail).font(theme.font(size: small)).foregroundStyle(ink.secondary).lineLimit(1).minimumScaleFactor(0.7) }
            }
        }
        .frame(width: s.width, height: s.height, alignment: .leading)
    }

    private func stacked(_ s: CGSize) -> some View {
        let showsCaption = reading.caption != nil && s.height > 44
        let extra = face == .palavras && reading.words != nil ? reading.value : nil
        let detail = [extra, reading.detail].compactMap(\.self).joined(separator: " · ")
        let showsDetail = !detail.isEmpty && (extra != nil || s.height > (showsCaption ? 62 : 40))
        let rows = (showsCaption ? 1.0 : 0) + (showsDetail ? 1.0 : 0)
        // Mesmo ampliado, o texto pequeno deixa ao valor o maior lugar.
        let small = typeSize.enlarge(min(max(min(s.height * 0.15, s.width * 0.17), 10), 22), upTo: s.height * (rows > 1 ? 0.17 : 0.22))
        return VStack(alignment: alignment, spacing: small * 0.2) {
            if showsCaption { CaptionText(reading: reading, size: small) }
            value(CGSize(width: s.width, height: max(8, s.height - rows * small * 1.5)))
            if showsDetail {
                // Se o pormenor não couber legível, sai sem deixar espaço; o VoiceOver diz sempre tudo.
                ViewThatFits(in: .horizontal) {
                    Text(detail).font(theme.font(size: small))
                    Text(detail).font(theme.font(size: max(9, small * 0.75)))
                    Text(detail).font(theme.font(size: max(9, small / typeSize.widgetScale * 0.75)))
                    if let extra { Text(extra).font(theme.font(size: small)) } else { Color.clear.frame(width: 0, height: 0) }
                }
                .foregroundStyle(ink.secondary).lineLimit(1)
            }
        }
        .frame(width: s.width, height: s.height, alignment: Alignment(horizontal: alignment, vertical: .center))
    }

    @ViewBuilder private func value(_ s: CGSize) -> some View {
        if face == .palavras, let words = reading.words {
            Text(words)
                .font(theme.font(size: min(s.height * 0.42, s.width * 0.21, 64)))
                .lineLimit(3).minimumScaleFactor(0.45).lineSpacing(0)
                .multilineTextAlignment(alignment == .leading ? .leading : .center)
        } else if face == .digital, reading.value.count <= 8, reading.value.contains(where: \.isNumber) {
            DigitCards(text: reading.value, space: s)
        } else {
            Text(reading.value)
                .font(theme.font(size: min(s.height * 0.8, s.width * 0.42, 120), isValue: true))
                .lineLimit(1).minimumScaleFactor(0.3)
        }
    }
}

/// Cada algarismo no seu cartão, como num relógio de palhetas.
private struct DigitCards: View {
    let text: String
    let space: CGSize
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink

    var body: some View {
        let wide = theme.theme.type == .sf_larga ? 1.25 : 1.0
        let digits = CGFloat(text.count(where: \.isNumber)), others = CGFloat(text.count) - digits
        let size = min(space.height * 0.72, space.width / ((digits * 0.94 + others * 0.62) * wide), 110)
        HStack(spacing: size * 0.08) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, character in
                if character.isNumber {
                    Text(String(character))
                        .frame(width: size * 0.84 * wide, height: size * 1.25)
                        .overlay { Rectangle().fill(ink.track).frame(height: 1) }
                        .overlay { RoundedRectangle(cornerRadius: size * 0.14).strokeBorder(ink.secondary.opacity(0.6), lineWidth: max(1, size * 0.025)) }
                } else {
                    Text(String(character)).foregroundStyle(ink.accent)
                }
            }
        }
        .font(theme.font(size: size, isValue: true))
        .lineLimit(1).fixedSize()
    }
}
