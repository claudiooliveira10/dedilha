import PainelModel
import PainelThemes
import SwiftUI

/// Uma tecla: ícone, título, estado e resultado da última ação.
struct KeyView: View {
    let key: KeyTile
    var isOn = false
    var outcome: ActionOutcome?
    let assets: (AssetKey) -> Data?
    /// Início do toque, antes de se saber se a ação avança.
    var pressed: () -> Void = {}
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            KeyLabel(key: key, caption: outcome?.caption, assets: assets)
        }
        .buttonStyle(PressReportingStyle(style: KeyButtonStyle(tint: key.tint, isOn: isOn, status: outcome?.status ?? .normal), pressed: pressed))
        .accessibilityLabel(key.spokenTitle)
        .help(key.showsTitle ? "" : key.spokenTitle)
    }
}

/// O estilo do tema, com aviso no instante em que o dedo toca.
private struct PressReportingStyle: ButtonStyle {
    let style: KeyButtonStyle
    let pressed: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        style.makeBody(configuration: configuration)
            .onChange(of: configuration.isPressed) { if configuration.isPressed { pressed() } }
    }
}

private struct KeyLabel: View {
    let key: KeyTile
    let caption: String?
    let assets: (AssetKey) -> Data?
    @Environment(\.keyInk) private var ink
    @Environment(\.panelTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { space in
            let size = space.size
            let title = caption ?? (key.showsTitle && !key.title.isEmpty ? key.title : nil)
            // Numa tecla baixa e larga, o ícone fica ao lado do título.
            let isRow = title != nil && size.height < 64 && size.width > size.height * 1.7
            let layout = isRow ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: size.height * 0.06))
            let isApp = if case .app = key.icon { true } else { false }
            let side = isRow ? min(size.height * 0.8, 40)
                : keyIconSide(size, shape: theme.theme.shape, isApp: isApp, hasTitle: title != nil, isLargeText: typeSize.isAccessibilitySize)
            layout {
                TileIconView(icon: key.icon, assets: assets)
                    .foregroundStyle(ink.accent)
                    .frame(width: side, height: side)
                if let title, isRow || size.height >= 40 {
                    Text(verbatim: title)
                        .font(theme.font(titleStyle(size)))
                        .foregroundStyle(ink.primary)
                        // Uma palavra só encolhe; com duas linhas partia-se a meio.
                        .lineLimit(size.height > 84 && title.contains(" ") ? 2 : 1)
                        .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.4 : 0.7)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func titleStyle(_ size: CGSize) -> Font.TextStyle {
        // Os estilos do macOS são mais pequenos do que os do iPadOS com o mesmo nome.
        #if os(macOS)
        let styles: [Font.TextStyle] = [.caption, .callout, .body, .title3, .title2]
        #else
        let styles: [Font.TextStyle] = [.caption2, .footnote, .callout, .headline, .title3]
        #endif
        return switch min(size.width, size.height * 1.4) {
        case ..<64: styles[0]
        case ..<84: styles[1]
        case ..<120: styles[2]
        case ..<160: styles[3]
        default: styles[4]
        }
    }
}

/// Lado do ícone por cima do título. `size` é o espaço dentro da forma: cápsulas e círculos deixam menos, e o ícone ocupa mais dele.
func keyIconSide(_ size: CGSize, shape: KeyShape, isApp: Bool, hasTitle: Bool, isLargeText: Bool) -> CGFloat {
    let isRound = shape == .capsula || shape == .circulo
    let share = switch (hasTitle, isApp) {
    case (false, _): 0.68
    case (true, _) where isLargeText: 0.3
    case (true, true): isRound ? 0.62 : 0.56
    case (true, false): 0.5
    }
    return min(size.height * share, size.width * 0.66, isApp ? 104 : 84)
}

extension KeyTile {
    /// Nome dito pelo VoiceOver: o título ou, se não houver, o que a tecla faz.
    var spokenTitle: String { title.isEmpty ? action.spokenName : title }
}

private extension DeckAction {
    var spokenName: String {
        switch self {
        case .none: text("Untitled key")
        case .openApp(_, let name): name.isEmpty ? text("Open App") : name
        case .runShortcut(let name, _): name.isEmpty ? text("Run Shortcut") : name
        case .openURL(let address): address.isEmpty ? text("Open Web Address") : address
        case .openOnPad(_, let name): name.isEmpty ? text("Open on the iPad") : name
        case .media(.playPause): text("Play/Pause")
        case .media(.next): text("Next Track")
        case .media(.previous): text("Previous Track")
        case .volume(.up): text("Volume Up")
        case .volume(.down): text("Volume Down")
        case .volume(.toggleMute): text("Mute")
        case .volume(.set(let level)): text("Volume \(level.formatted(.percent.precision(.fractionLength(0))))")
        case .toggleMicMute: text("Mute Microphone")
        case .copyText: text("Copy Text")
        case .toggleKeepAwake: text("Keep Mac Awake")
        case .openScreenshotTool: text("Screenshot Tool")
        case .startScreenSaver: text("Screen Saver")
        case .openPage: text("Open Page")
        case .goBack: text("Go Back")
        case .sequence: text("Sequence")
        }
    }
}
