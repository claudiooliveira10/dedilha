import ImageIO
import PainelModel
import SwiftUI

/// Ícone de uma tecla ou página, ajustado ao espaço que lhe derem. Símbolos usam a cor em vigor (`foregroundStyle`).
public struct TileIconView: View {
    let icon: TileIcon
    let assets: (AssetKey) -> Data?

    public init(icon: TileIcon, assets: @escaping (AssetKey) -> Data?) {
        self.icon = icon
        self.assets = assets
    }

    public var body: some View {
        GeometryReader { space in
            let side = min(space.size.width, space.size.height)
            content(side: side).frame(width: space.size.width, height: space.size.height)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func content(side: CGFloat) -> some View {
        switch icon {
        case .symbol(let name): symbol(Self.available(name) ?? "questionmark.square.dashed", side: side)
        case .emoji(let emoji): Text(verbatim: emoji).font(.system(size: side * 0.84)).lineLimit(1).minimumScaleFactor(0.2)
        case .app(let bundleID): picture(.appIcon(bundleID: bundleID), side: side, missing: Self.appSymbols[bundleID] ?? "app.dashed")
        case .image(let id): picture(.image(assetID: id), side: side, missing: "photo")
        }
    }

    private func symbol(_ name: String, side: CGFloat) -> some View {
        Image(systemName: name).font(.system(size: side * 0.78, weight: .medium)).fixedSize()
    }

    @ViewBuilder private func picture(_ key: AssetKey, side: CGFloat, missing: String) -> some View {
        if let image = assets(key).flatMap({ IconCache.image($0, for: key) }) {
            let isPhoto = if case .image = key { true } else { false }
            Image(decorative: image, scale: 1).resizable().interpolation(.high)
                .aspectRatio(contentMode: isPhoto ? .fill : .fit)
                // Os ícones do macOS trazem uma margem transparente à volta: sem isto pareciam mais pequenos do que os símbolos.
                .frame(width: isPhoto ? side : side * 1.2, height: isPhoto ? side : side * 1.2)
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: isPhoto ? side * 0.2 : 0, style: .continuous))
        } else {
            symbol(missing, side: side)
        }
    }

    /// Enquanto o ícone verdadeiro não chega do Mac (ou sem Mac).
    private static let appSymbols = [
        "com.apple.Safari": "safari", "com.apple.mail": "envelope", "com.apple.iCal": "calendar", "com.apple.MobileSMS": "message",
        "com.apple.finder": "folder", "com.apple.Notes": "note.text", "com.apple.reminders": "checklist", "com.apple.Music": "music.note",
        "com.apple.podcasts": "mic.circle", "com.apple.TV": "tv", "com.apple.Photos": "photo.on.rectangle", "com.apple.FaceTime": "video",
        "com.apple.freeform": "scribble.variable", "com.apple.calculator": "plus.forwardslash.minus", "com.apple.systempreferences": "gearshape",
    ]

    /// O símbolo, ou o seu nome antigo em sistemas anteriores ao 18; `nil` se não houver nenhum.
    nonisolated public static func available(_ name: String) -> String? {
        if exists(name) { return name }
        let old = name.replacing("arrow.trianglehead.", with: "arrow.").replacing("microphone", with: "mic").replacing("text.document", with: "doc.text").replacing("document", with: "doc")
        return exists(old) ? old : nil
    }

    nonisolated private static func exists(_ name: String) -> Bool {
        #if os(macOS)
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #else
        UIImage(systemName: name) != nil
        #endif
    }
}

/// Imagens já descodificadas e reduzidas, para não repetir esse trabalho a cada desenho.
@MainActor private enum IconCache {
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 300
        return cache
    }()

    static func image(_ data: Data, for key: AssetKey) -> CGImage? {
        let name = "\(key)|\(data.count)" as NSString
        if let ready = cache.object(forKey: name) { return ready }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        cache.setObject(image, forKey: name)
        return image
    }
}
