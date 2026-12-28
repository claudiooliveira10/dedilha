import ImageIO
import PainelModel
import PainelThemes
import SwiftUI

struct MicWidget: View {
    let isMuted: Bool?
    @Environment(WidgetData.self) private var data
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink

    var body: some View {
        if let isMuted {
            Button { data.perform(.toggleMicMute) } label: {
                GeometryReader { g in
                    let side = min(g.size.width, g.size.height), isWide = g.size.width > g.size.height * 1.5
                    let layout = isWide ? AnyLayout(HStackLayout(spacing: side * 0.16)) : AnyLayout(VStackLayout(spacing: side * 0.07))
                    layout {
                        // A forma cheia diz "ligado"; só o contorno, "desligado".
                        Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                            .font(.system(size: min(side * 0.3, 60), weight: .semibold))
                            .foregroundStyle(isMuted ? ink.error : ink.onAccent)
                            .frame(width: min(side * 0.66, 130), height: min(side * 0.62, 120))
                            .background {
                                if isMuted { TileShape(theme.theme.shape).stroke(ink.error, lineWidth: 2) } else { TileShape(theme.theme.shape).fill(ink.accent) }
                            }
                        Text(isMuted ? say("Mic off") : say("Mic on")).font(theme.font(size: min(max(side * 0.16, 12), 26))).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(width: g.size.width, height: g.size.height)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(WidgetPress())
            .accessibilityLabel(say("Microphone"))
            .accessibilityValue(isMuted ? say("Mic off") : say("Mic on"))
        } else {
            Notice(symbol: "mic", title: say("Microphone"), message: say("This microphone can’t be muted from here"))
        }
    }
}

struct FrontAppWidget: View {
    let bundleID: String?
    let name: String?
    @Environment(WidgetData.self) private var data
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink

    var body: some View {
        if let name {
            GeometryReader { g in
                let side = min(g.size.width, g.size.height), isWide = g.size.width > g.size.height * 1.5
                let layout = isWide ? AnyLayout(HStackLayout(spacing: side * 0.16)) : AnyLayout(VStackLayout(spacing: side * 0.06))
                layout {
                    icon.frame(width: side * (isWide ? 0.8 : 0.62), height: side * (isWide ? 0.8 : 0.62))
                    VStack(alignment: isWide ? .leading : .center, spacing: 2) {
                        if side > 60, isWide || side > 130 { Text(say("Active app")).font(theme.font(size: min(max(side * 0.13, 10), 18))).foregroundStyle(ink.secondary) }
                        Text(name).font(theme.font(size: min(max(side * (isWide ? 0.24 : 0.15), 12), 34)))
                    }
                    .lineLimit(1).minimumScaleFactor(0.55)
                }
                .frame(width: g.size.width, height: g.size.height)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(say("Active app"))
            .accessibilityValue(name)
        } else {
            Notice(symbol: WidgetKind.frontApp.symbol, title: say("Active app"), message: say("Waiting for the Mac"))
        }
    }

    /// A chave inclui o conteúdo: uma app atualizada pode trazer outro ícone.
    static func picture(_ bundleID: String, _ data: WidgetData) -> CGImage? {
        data.assets(.appIcon(bundleID: bundleID)).flatMap { png in Pictures.image(id: "app.\(bundleID).\(png.hashValue)") { png } }
    }

    @ViewBuilder private var icon: some View {
        if let bundleID, let image = Self.picture(bundleID, data) {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
        } else {
            Image(systemName: "macwindow").resizable().scaledToFit().foregroundStyle(ink.accent)
        }
    }
}

struct NoteWidget: View {
    let tile: WidgetTile
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.panelTheme) private var theme
    @Environment(\.keyInk) private var ink

    var body: some View {
        if let note = tile.option(WidgetOption.text) {
            GeometryReader { g in
                let side = min(g.size.width, g.size.height), size = typeSize.enlarge(min(max(side * 0.13, 13), 28), upTo: side * 0.17)
                VStack(alignment: .leading, spacing: size * 0.4) {
                    if let title = tile.option(WidgetOption.title) { Text(title).font(theme.font(size: size * 0.8)).foregroundStyle(ink.accent).lineLimit(1) }
                    Text(note).font(theme.font(size: size)).minimumScaleFactor(0.55).lineSpacing(size * 0.15)
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            }
            .accessibilityElement(children: .combine)
        } else {
            Notice(symbol: tile.kind.symbol, title: tile.name, message: say("Edit to write a note"))
        }
    }
}

struct PhotoWidget: View {
    let tile: WidgetTile
    @Environment(WidgetData.self) private var data

    var body: some View {
        let ids = (tile.options[WidgetOption.photos] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if ids.isEmpty {
            Notice(symbol: tile.kind.symbol, title: tile.name, message: say("Edit to add photos"))
        } else if ids.count == 1 {
            photo(ids[0])
        } else {
            // Uma fotografia por minuto.
            TimelineView(.everyMinute) { photo(ids[Int($0.date.timeIntervalSince1970 / 60) % ids.count]) }
        }
    }

    @ViewBuilder private func photo(_ id: String) -> some View {
        if let image = Pictures.image(id: id, load: { data.assets(.image(assetID: id)) }) {
            Color.clear
                .overlay { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(say("Photo"))
                .accessibilityAddTraits(.isImage)
        } else {
            Notice(symbol: "photo.badge.exclamationmark", title: tile.name, message: say("Photo not on this device yet"))
        }
    }
}

/// Imagens já descodificadas; o sistema liberta-as quando falta memória.
@MainActor enum Pictures {
    private static let cache = NSCache<NSString, CGImage>()

    static func image(id: String, load: () -> Data?) -> CGImage? {
        if let ready = cache.object(forKey: id as NSString) { return ready }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary
        guard let data = load(), let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        cache.setObject(image, forKey: id as NSString, cost: image.bytesPerRow * image.height)
        return image
    }
}
