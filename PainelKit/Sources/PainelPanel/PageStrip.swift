import PainelModel
import PainelThemes
import SwiftUI

/// Páginas do nível em que se está, com o botão de voltar. Desenhada sobre o fundo do tema.
struct PageStrip: View {
    let pages: [Page]
    /// Páginas dentro da atual: a editar, chega-se a elas mesmo sem uma tecla que as abra.
    let children: [Page]
    let current: UUID
    let canGoBack: Bool
    let assets: (AssetKey) -> Data?
    let open: (UUID) -> Void
    let goBack: () -> Void
    /// Só a editar: junta uma página principal.
    let add: (() -> Void)?
    @Environment(\.panelTheme) private var theme

    var body: some View {
        HStack(spacing: 4) {
            if canGoBack {
                Button(action: goBack) {
                    Image(systemName: "chevron.backward").font(.title3.weight(.semibold)).modifier(PanelCaption())
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .keyboardShortcut("[", modifiers: .command)
                .accessibilityLabel(text("Back"))
            }
            ViewThatFits(in: .horizontal) {
                chips
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) { chips }
                        .scrollIndicators(.never)
                        .onAppear { scroll.scrollTo(current) }
                        .onChange(of: current) { withAnimation { scroll.scrollTo(current) } }
                }
            }
            .frame(maxWidth: .infinity)
            // Equilibra o botão de voltar, para as páginas ficarem ao centro.
            if canGoBack { Color.clear.frame(width: 44, height: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text("Pages"))
    }

    private var chips: some View {
        HStack(spacing: 4) {
            ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                chip(page).keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)"))) : nil)
            }
            if !children.isEmpty {
                Image(systemName: "chevron.forward").font(.footnote.weight(.bold)).modifier(PanelCaption()).accessibilityHidden(true)
                ForEach(children) { chip($0) }
            }
            if let add {
                Button(action: add) {
                    Image(systemName: "plus").font(.subheadline.weight(.bold)).modifier(PanelCaption())
                        .frame(width: 44, height: 34)
                        .overlay { Capsule().strokeBorder(theme.textOnBackground, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
                        .frame(minHeight: 44).contentShape(.rect)
                }
                .accessibilityLabel(text("New Page"))
                .help(text("New Page"))
            }
        }
    }

    private func chip(_ page: Page) -> some View {
        let isCurrent = page.id == current
        return Button { open(page.id) } label: {
            HStack(spacing: 6) {
                TileIconView(icon: page.icon, assets: assets).frame(width: 20, height: 20)
                Text(verbatim: page.name).font(theme.font(.subheadline)).lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .modifier(ChipSurface(isCurrent: isCurrent))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel(page.name)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .id(page.id)
    }
}

private struct ChipSurface: ViewModifier {
    let isCurrent: Bool
    @Environment(\.panelTheme) private var theme

    @ViewBuilder func body(content: Content) -> some View {
        if isCurrent {
            content.foregroundStyle(theme.background).background(theme.textOnBackground, in: .capsule)
        } else {
            content.modifier(PanelCaption())
        }
    }
}

/// Aviso com o par de cores do fundo trocado: lê-se em qualquer tema.
struct NoticeView: View {
    let notice: PanelNotice
    let dismiss: () -> Void
    let act: (PanelNotice.Action) -> Void
    @Environment(\.panelTheme) private var theme

    var body: some View {
        HStack(spacing: 14) {
            Button(action: dismiss) {
                HStack(spacing: 12) {
                    Image(systemName: notice.symbol).font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: notice.title).font(.headline)
                        Text(verbatim: notice.advice).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                }
                .contentShape(.rect)
            }
            .accessibilityHint(text("Dismisses this message"))
            if let action = notice.action {
                Button { act(action) } label: {
                    Text(verbatim: action.title).font(.headline).foregroundStyle(theme.textOnBackground)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .background(theme.background, in: .capsule)
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.background)
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(theme.textOnBackground, in: .rect(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.background, lineWidth: 2) }
        .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        .frame(maxWidth: 520)
    }
}
