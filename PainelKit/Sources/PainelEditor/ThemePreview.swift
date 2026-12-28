import PainelModel
import PainelPanel
import PainelThemes
import SwiftUI

/// Uma tecla desenhada com o tema em vigor no ambiente.
struct KeySample: View {
    let key: KeyTile
    var isOn = false
    var image: (AssetKey) -> Data? = { _ in nil }
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) { KeySampleLabel(key: key, image: image) }
            .buttonStyle(KeyButtonStyle(tint: key.tint, isOn: isOn, status: .normal))
    }
}

private struct KeySampleLabel: View {
    let key: KeyTile
    let image: (AssetKey) -> Data?
    @Environment(\.keyInk) private var ink
    @Environment(\.panelTheme) private var theme

    var body: some View {
        GeometryReader { space in
            let hasTitle = key.showsTitle && !key.title.isEmpty
            let side = min(space.size.height * (hasTitle ? 0.5 : 0.68), space.size.width * 0.66)
            VStack(spacing: space.size.height * 0.06) {
                TileIconView(icon: key.icon, assets: image).foregroundStyle(ink.accent).frame(width: side, height: side)
                if hasTitle {
                    Text(verbatim: key.title).font(theme.font(size: max(9, min(16, space.size.height * 0.2)))).foregroundStyle(ink.primary)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .frame(width: space.size.width, height: space.size.height)
        }
    }
}

/// Um painel de amostra. Desenha-se sempre com 480 × 300 e reduz-se, para o tema manter as proporções reais.
struct ThemePreview: View {
    let theme: ResolvedTheme
    /// Com ajustes, as teclas respondem ao toque, com som se estiver ligado.
    var tryingOut: ThemeOverrides?

    static let base = CGSize(width: 480, height: 300)
    @State private var isOn = true

    var body: some View {
        GeometryReader { space in
            let scale = space.size.width / Self.base.width
            sample
                .frame(width: Self.base.width, height: Self.base.height)
                .background { PanelBackground() }
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
        }
        .aspectRatio(Self.base.width / Self.base.height, contentMode: .fit)
        .clipped()
        .environment(\.panelTheme, theme)
        .allowsHitTesting(tryingOut != nil)
        .accessibilityHidden(tryingOut == nil)
    }

    private var sample: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(loc("My Panel")).font(theme.font(size: 19)).modifier(PanelCaption()).padding(.leading, 4)
            Grid(horizontalSpacing: theme.spacing, verticalSpacing: theme.spacing) {
                GridRow {
                    ClockSample().modifier(TileSurface()).gridCellColumns(2)
                    key("playpause.fill", loc("Play"))
                    key("moon.fill", loc("Focus"), isOn: isOn) { isOn.toggle() }
                }
                GridRow {
                    key("envelope.fill", loc("Mail"))
                    key("camera.viewfinder", loc("Capture"))
                    key("speaker.wave.2.fill", loc("Volume"))
                    key("star.fill", loc("Ideas"))
                }
            }
        }
        .padding(18)
    }

    private func key(_ symbol: String, _ title: String, isOn: Bool = false, action: @escaping () -> Void = {}) -> some View {
        KeySample(key: KeyTile(title: title, icon: .symbol(symbol), action: .none), isOn: isOn, action: {
            if let tryingOut { KeyFeedback.shared.press(theme, tryingOut) }
            action()
        })
    }
}

private struct ClockSample: View {
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "10:24").font(theme.font(size: 40, isValue: true)).foregroundStyle(ink.primary)
            Capsule().fill(ink.track).frame(width: 120, height: 6).overlay(alignment: .leading) { Capsule().fill(ink.accent).frame(width: 74) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

/// Escolha visual: cada opção mostra-se aplicada ao próprio tema.
struct OptionStrip<Option: ThemeOption>: View {
    let title: String
    let options: [Option]
    /// `nil` = a do tema de base, quando há `inherited`.
    @Binding var selection: Option?
    /// Tema com a opção aplicada (`nil` = sem ajuste).
    let preview: (Option?) -> ResolvedTheme
    var allowsNone = false
    var isBackground = false

    private var entries: [Option?] { (allowsNone ? [nil] : []) + options.map(Optional.some) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(title, value: selection?.title ?? loc("From the Theme"))
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) { ForEach(entries, id: \.self) { entry($0) } }.padding(4)
                }
                .frame(height: 92)
                .onAppear { reader.scrollTo(selection, anchor: .center) }
            }
        }
    }

    private func entry(_ option: Option?) -> some View {
        let isSelected = option == selection, name = option?.title ?? loc("From the Theme")
        return Button { selection = option } label: { Color.clear.frame(width: 84, height: 80).contentShape(.rect) }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(name)
        // A amostra fica atrás do botão: uma tecla dentro do botão ficava com o toque.
        .background {
            Group {
                if isBackground { Color.clear } else { KeySample(key: KeyTile(title: "", icon: .symbol(option == nil ? "paintpalette" : "star.fill"), action: .none)).padding(9) }
            }
            .frame(width: 84, height: 80)
            .background { PanelBackground() }
            .clipShape(.rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isSelected ? 3 : 1) }
            .environment(\.panelTheme, preview(option))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .id(option)
    }
}
