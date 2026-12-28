import PainelModel
import PainelThemes
import SwiftUI

/// Um widget completo, já com a superfície do tema. Precisa de `WidgetData` no ambiente.
/// `id` deve ser o `Tile.id`: distingue temporizadores iguais e guarda a contagem de cada um.
public struct WidgetView: View {
    let tile: WidgetTile
    let size: GridFrame
    let id: UUID?
    @Environment(WidgetData.self) private var data
    @Environment(\.panelTheme) private var theme

    public init(tile: WidgetTile, size: GridFrame, id: UUID? = nil) { self.tile = tile; self.size = size; self.id = id }

    public var body: some View {
        content.modifier(TileSurface(tint: tile.tint))
    }

    private var timerID: String { id?.uuidString ?? "\(tile.kind.rawValue)-\(tile.name)" }
    private var isSmall: Bool { size.width * size.height == 1 }

    @ViewBuilder private var content: some View {
        if tile.kind.needsMac {
            if let mac = data.liveMac {
                macContent(mac)
            } else {
                Notice(symbol: tile.kind.symbol, title: String(localized: tile.kind.title), message: say("Not connected to the Mac"), badge: "xmark.circle.fill")
            }
        } else {
            switch tile.kind {
            case .worldClock: WorldClockWidget(tile: tile)
            case .date: DateWidget(tile: tile, size: size)
            case .weather: WeatherWidget(tile: tile, size: size)
            case .timer: TimerWidget(tile: tile, id: timerID, isSmall: isSmall)
            case .stopwatch: StopwatchWidget(tile: tile, id: timerID, isSmall: isSmall)
            case .pomodoro: PomodoroWidget(tile: tile, id: timerID, isSmall: isSmall)
            case .note: NoteWidget(tile: tile)
            case .photo: PhotoWidget(tile: tile)
            case .agenda, .reminders: AgendaWidget(tile: tile, isSmall: isSmall)
            default: ClockWidget(tile: tile, zone: nil, caption: nil)
            }
        }
    }

    @ViewBuilder private func macContent(_ mac: MacState) -> some View {
        switch tile.kind {
        case .nowPlaying: NowPlayingWidget(tile: tile, track: mac.nowPlaying, size: size)
        case .volume: VolumeWidget(tile: tile, volume: mac.volume, isMuted: mac.isMuted ?? false, isSmall: isSmall)
        case .micLevelMute: MicWidget(isMuted: mac.isMicMuted)
        case .frontApp: FrontAppWidget(bundleID: mac.frontAppBundleID, name: mac.frontAppName)
        case .aiUsage: AIUsageWidget(usage: mac.aiUsage, isSmall: isSmall, face: tile.face(theme: theme.theme))
        default: StatsWidget(tile: tile, stats: mac.stats, size: size)
        }
    }
}

/// Estado sem dados: diz o que falta, sem inventar valores.
struct Notice: View {
    let symbol: String
    let title: String
    let message: String
    var badge: String?
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height), isWide = g.size.width > g.size.height * 1.7
            let text = typeSize.enlarge(min(max(side * 0.13, 10), 18), upTo: side * 0.17)
            let layout = isWide ? AnyLayout(HStackLayout(spacing: side * 0.14)) : AnyLayout(VStackLayout(spacing: side * 0.05))
            layout {
                Image(systemName: symbol)
                    .font(.system(size: min(side * 0.3, 52)))
                    .foregroundStyle(ink.secondary)
                    .overlay(alignment: .bottomTrailing) {
                        if let badge { Image(systemName: badge).font(.system(size: min(side * 0.14, 24), weight: .bold)).foregroundStyle(ink.warning).offset(x: side * 0.1, y: side * 0.04) }
                    }
                VStack(alignment: isWide ? .leading : .center, spacing: 1) {
                    if side > 90 || isWide { Text(title).font(theme.font(size: text * 1.1)).lineLimit(1) }
                    Text(message).font(theme.font(size: text)).foregroundStyle(ink.secondary).lineLimit(3)
                        .multilineTextAlignment(isWide ? .leading : .center)
                }
                .minimumScaleFactor(0.6)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(message)
    }
}

/// Botão redondo dentro de um widget.
struct WidgetButton: View {
    let symbol: String
    let label: String
    var isMain = false
    var side: CGFloat = 44
    let action: () -> Void
    @Environment(\.keyInk) private var ink

    var body: some View {
        // Alvo de 44 pontos, sem invadir o botão do lado (intervalo de 0,3).
        let reach = min(max(0, (44 - side) / 2), side * 0.15)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: side * 0.4, weight: .bold))
                .foregroundStyle(isMain ? ink.onAccent : ink.accent)
                .frame(width: side, height: side)
                .background { if isMain { Circle().fill(ink.accent) } else { Circle().strokeBorder(ink.accent, lineWidth: 1.5) } }
                .padding(reach)
                .contentShape(Rectangle())
        }
        .buttonStyle(WidgetPress())
        .accessibilityLabel(label)
        .padding(-reach)
    }
}

struct WidgetPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
    }
}

/// Mostrador com botões: por baixo, ou ao lado em widgets largos.
struct WithControls<Main: View, Controls: View>: View {
    /// Quantos botões têm de caber lado a lado.
    let count: Int
    @ViewBuilder let main: Main
    @ViewBuilder let controls: (CGFloat) -> Controls

    var body: some View {
        GeometryReader { g in
            let isWide = g.size.width > g.size.height * 2
            // Os botões e os intervalos têm de caber, mesmo numa peça muito pequena.
            let side = min(max(min(g.size.width, g.size.height) * 0.22, 44), 60, g.size.width * (isWide ? 0.6 : 1) / (CGFloat(count) * 1.3 - 0.3), g.size.height)
            let layout = isWide ? AnyLayout(HStackLayout(spacing: side * 0.3)) : AnyLayout(VStackLayout(spacing: side * 0.2))
            layout {
                main
                HStack(spacing: side * 0.3) { controls(side) }.fixedSize()
            }
        }
    }
}
