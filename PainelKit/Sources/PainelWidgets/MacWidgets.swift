import PainelModel
import PainelThemes
import SwiftUI

struct StatsWidget: View {
    let tile: WidgetTile
    let stats: SystemStats?
    let size: GridFrame
    @Environment(WidgetData.self) private var data
    @Environment(\.panelTheme) private var theme

    var body: some View {
        if let stats, tile.kind != .battery || stats.batteryLevel != nil {
            let face = tile.face(theme: theme.theme)
            if tile.kind == .network {
                NetworkView(stats: stats, history: data.history, face: face)
            } else if tile.kind == .cpu, size.width > 1, size.height > 1 {
                VStack(spacing: 6) {
                    Dial(reading: reading(stats), face: face)
                    Spark(series: [data.history.map(\.cpu)], ceiling: 1, face: face).frame(maxHeight: 56)
                }
            } else {
                Dial(reading: reading(stats), face: face)
            }
        } else {
            Notice(symbol: tile.kind.symbol, title: String(localized: tile.kind.title),
                   message: stats == nil ? say("Waiting for the Mac") : say("This Mac has no battery"))
        }
    }

    private func reading(_ s: SystemStats) -> Reading {
        let level: Double, detail: String?, symbol: String
        let short = switch tile.kind { case .cpu: say("CPU"); case .battery: say("Battery"); default: String?.none }
        switch tile.kind {
        case .memory:
            level = s.memoryTotal > 0 ? Double(s.memoryUsed) / Double(s.memoryTotal) : 0
            detail = say("\(bytes(Double(s.memoryUsed), .memory)) of \(bytes(Double(s.memoryTotal), .memory))"); symbol = tile.kind.symbol
        case .battery:
            level = s.batteryLevel ?? 0
            let charging = s.isCharging == true
            detail = charging ? say("Charging") : level <= 0.2 ? say("Low battery") : nil
            symbol = charging ? "battery.100percent.bolt" : level <= 0.2 ? "battery.25percent" : tile.kind.symbol
        default:
            level = s.cpu; detail = nil; symbol = tile.kind.symbol
        }
        return Reading(value: level.formatted(.percent.precision(.fractionLength(0))), caption: String(localized: tile.kind.title),
                       detail: detail, words: percentInWords(level), level: level, symbol: symbol, short: short)
    }
}

func bytes(_ n: Double, _ style: ByteCountFormatStyle.Style = .file) -> String {
    Int64(max(0, n)).formatted(.byteCount(style: style, spellsOutZero: false))
}

private struct NetworkView: View {
    let stats: SystemStats
    let history: [SystemStats]
    let face: WidgetFace
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink

    var body: some View {
        GeometryReader { g in
            let isWide = g.size.width > g.size.height * 1.7, isTiny = g.size.height < 110 && !isWide
            let text = min(max(min(g.size.height * (isTiny ? 0.2 : 0.17), g.size.width * 0.13), 11), 30)
            let layout = isWide ? AnyLayout(HStackLayout(spacing: g.size.height * 0.12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: g.size.height * 0.05))
            layout {
                VStack(alignment: .leading, spacing: text * 0.25) {
                    if g.size.height > 70 {
                        CaptionText(reading: Reading(value: "", caption: say("Network"), symbol: WidgetKind.network.symbol), size: text * 0.7)
                    }
                    row("arrow.down", stats.bytesInPerSecond, text)
                    row("arrow.up", stats.bytesOutPerSecond, text)
                }
                .frame(width: isWide ? g.size.width * 0.48 : nil, alignment: .leading)
                Spark(series: [history.map(\.bytesInPerSecond), history.map(\.bytesOutPerSecond)], ceiling: nil, face: face)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(say("Network"))
        .accessibilityValue(say("Receiving \(rate(stats.bytesInPerSecond)), sending \(rate(stats.bytesOutPerSecond))"))
    }

    private func rate(_ n: Double) -> String { "\(bytes(n))/s" }

    private func row(_ symbol: String, _ n: Double, _ size: CGFloat) -> some View {
        HStack(spacing: size * 0.3) {
            Image(systemName: symbol).font(.system(size: size * 0.75, weight: .bold)).foregroundStyle(ink.accent)
            Text(rate(n)).font(theme.font(size: size, isValue: true))
        }
        .lineLimit(1).minimumScaleFactor(0.5)
    }
}

/// Últimos valores recebidos, em barras, área ou linha conforme o mostrador. Sem amostras, fica vazio.
private struct Spark: View {
    let series: [[Double]]
    /// Topo da escala; `nil` = o maior valor à vista.
    let ceiling: Double?
    let face: WidgetFace
    @Environment(\.keyInk) private var ink

    var body: some View {
        Canvas { context, size in
            let top = max(ceiling ?? series.joined().max() ?? 0, .leastNonzeroMagnitude), length = WidgetData.historyLength
            let step = size.width / CGFloat(length), base = Path { $0.move(to: CGPoint(x: 0, y: size.height - 0.5)); $0.addLine(to: CGPoint(x: size.width, y: size.height - 0.5)) }
            context.stroke(base, with: .color(ink.track), lineWidth: 1)
            for (i, values) in series.enumerated() {
                let color = i == 0 ? ink.accent : ink.secondary
                func point(_ n: Int) -> CGPoint { CGPoint(x: size.width - step * (CGFloat(values.count - n) - 0.5), y: size.height - 2 - (size.height - 4) * min(values[n] / top, 1)) }
                if i == 0, [.barra, .blocos, .regua, .digital].contains(face) {
                    for n in values.indices {
                        let p = point(n)
                        context.fill(Path(CGRect(x: p.x - step * 0.35, y: p.y, width: step * 0.7, height: size.height - p.y)), with: .color(color))
                    }
                } else if values.count > 1 {
                    let line = Path { p in p.move(to: point(0)); for n in values.indices.dropFirst() { p.addLine(to: point(n)) } }
                    if i == 0, [.nivel, .onda, .ampulheta, .petalas].contains(face) {
                        var area = line
                        area.addLine(to: CGPoint(x: point(values.count - 1).x, y: size.height)); area.addLine(to: CGPoint(x: point(0).x, y: size.height)); area.closeSubpath()
                        context.fill(area, with: .color(color.opacity(0.35)))
                    }
                    context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: i == 0 ? 2.5 : 1.5, lineCap: .round, lineJoin: .round, dash: i == 0 ? [] : [4, 4]))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct NowPlayingWidget: View {
    let tile: WidgetTile
    let track: NowPlaying?
    let size: GridFrame
    @Environment(WidgetData.self) private var data
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink

    var body: some View {
        if size.width * size.height == 1 {
            Button { data.perform(.media(.playPause)) } label: {
                VStack(spacing: 4) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.system(size: 28)).foregroundStyle(ink.accent).frame(maxHeight: .infinity)
                    Text(title).font(theme.font(.caption)).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(WidgetPress())
            .accessibilityLabel(isPlaying ? say("Pause") : say("Play"))
            .accessibilityValue([track?.title, track?.artist].compactMap(\.self).joined(separator: ", "))
        } else {
            WithControls(count: 3) {
                GeometryReader { g in info(g.size) }
            } controls: { side in
                WidgetButton(symbol: "backward.fill", label: say("Previous"), side: side) { data.perform(.media(.previous)) }
                WidgetButton(symbol: isPlaying ? "pause.fill" : "play.fill", label: isPlaying ? say("Pause") : say("Play"), isMain: true, side: side) { data.perform(.media(.playPause)) }
                WidgetButton(symbol: "forward.fill", label: say("Next"), side: side) { data.perform(.media(.next)) }
            }
        }
    }

    private var isPlaying: Bool { track?.isPlaying ?? false }
    private var title: String { track.map { $0.title.nonEmpty ?? say("Untitled") } ?? say("Nothing playing") }
    private var level: Double? {
        guard let p = track?.position, let d = track?.duration, d > 0 else { return nil }
        return min(max(p / d, 0), 1)
    }

    private func info(_ s: CGSize) -> some View {
        let face = tile.face(theme: theme.theme), text = typeSize.enlarge(min(max(s.height * 0.2, 13), 30), upTo: s.height * 0.2)
        let isSide = switch face.layout { case .around, .picture, .column: s.width > 150 && s.height > 50; default: false }
        return HStack(spacing: s.width * 0.05) {
            if isSide, let level { FaceArt(face: face, value: level)
                .overlay { if case .around = face.layout { Image(systemName: "music.note").font(.system(size: min(s.height * 0.26, s.width * 0.1))).foregroundStyle(ink.accent) } }
                .frame(width: min(s.height * 0.85, s.width * 0.32) * (face == .nivel ? 0.5 : 1), height: min(s.height * 0.85, s.width * 0.45)) }
            VStack(alignment: .leading, spacing: text * 0.15) {
                Text(title).font(theme.font(size: text)).lineLimit(s.height > 90 ? 2 : 1).minimumScaleFactor(0.6)
                if let artist = track?.artist.nonEmpty { Text(artist).font(theme.font(size: text * 0.72)).foregroundStyle(ink.secondary).lineLimit(1).minimumScaleFactor(0.7) }
                if !isSide, let level, s.height > 56 {
                    FaceArt(face: [.digital, .nivel, .ampulheta].contains(face) || face.isDial ? .barra : face, value: level).frame(height: min(max(s.height * 0.12, 6), stripHeight(face)))
                        .padding(.top, text * 0.2)
                }
                if s.height > 80, let p = track?.position, let d = track?.duration {
                    Text(verbatim: "\(clockText(p)) / \(clockText(d))").font(theme.font(size: max(10, text * 0.55), isValue: true)).foregroundStyle(ink.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: s.width, height: s.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(say("Now playing"))
        .accessibilityValue([title, track?.artist].compactMap(\.self).joined(separator: ", "))
    }

    private func stripHeight(_ face: WidgetFace) -> CGFloat {
        switch face { case .regua, .blocos, .onda: 28; default: 10 }
    }
}

struct VolumeWidget: View {
    let tile: WidgetTile
    let volume: Double?
    let isMuted: Bool
    let isSmall: Bool
    @Environment(WidgetData.self) private var data
    @Environment(\.panelTheme) private var theme
    /// Valor sob o dedo, até o Mac confirmar.
    @State private var dragged: Double?
    @State private var sentAt = Date.distantPast

    var body: some View {
        if let volume {
            let face = tile.face(theme: theme.theme), level = dragged ?? volume
            if isSmall { slider(level, face) } else {
                WithControls(count: 1) { slider(level, face) } controls: { side in
                    WidgetButton(symbol: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: isMuted ? say("Unmute") : say("Mute"), isMain: isMuted, side: side) {
                        data.perform(.volume(.toggleMute))
                    }
                }
            }
        } else {
            Notice(symbol: tile.kind.symbol, title: String(localized: tile.kind.title), message: say("This output has no volume control"))
        }
    }

    private func slider(_ level: Double, _ face: WidgetFace) -> some View {
        GeometryReader { g in
            Dial(reading: Reading(value: level.formatted(.percent.precision(.fractionLength(0))), caption: String(localized: tile.kind.title),
                                  detail: isMuted ? say("Muted") : nil, words: percentInWords(level), level: level,
                                  symbol: isMuted ? "speaker.slash.fill" : tile.kind.symbol), face: face)
                .contentShape(Rectangle())
                .highPriorityGesture(DragGesture(minimumDistance: 4)
                    .onChanged { set(level: SliderMath.level(start: $0.startLocation, now: $0.location, from: volume ?? 0, size: g.size, face: face), final: false) }
                    .onEnded { set(level: SliderMath.level(start: $0.startLocation, now: $0.location, from: volume ?? 0, size: g.size, face: face), final: true) })
        }
        .onChange(of: volume) { if Date.now.timeIntervalSince(sentAt) > 0.4 { dragged = nil } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: tile.kind.title))
        .accessibilityValue(level.formatted(.percent.precision(.fractionLength(0))) + (isMuted ? ", " + say("Muted") : ""))
        .accessibilityAdjustableAction { set(level: level + ($0 == .increment ? 0.05 : -0.05), final: true) }
    }

    /// No máximo dez envios por segundo enquanto se arrasta; o último vai sempre.
    private func set(level: Double, final: Bool) {
        let level = min(max(level, 0), 1)
        dragged = level
        if final || Date.now.timeIntervalSince(sentAt) > 0.1 {
            sentAt = .now
            data.perform(.volume(.set(level)))
        }
        guard final else { return }
        // Se o Mac não confirmar, volta a mostrar o valor real.
        let sent = sentAt
        Task {
            try? await Task.sleep(for: .seconds(1))
            if sentAt == sent { dragged = nil }
        }
    }
}
