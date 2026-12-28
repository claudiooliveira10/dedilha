#if os(macOS)
import AppKit
import PainelModel

enum AppCatalog {
    static let folders = ["/Applications", "/System/Applications"].map { URL(filePath: $0) }

    /// Apps nas pastas dadas (até três níveis) mais `extra`, sem repetições e por ordem alfabética.
    @concurrent static func apps(in folders: [URL], extra: [URL]) async -> [MacApp] {
        var found: [String: MacApp] = [:]
        for url in folders.flatMap({ appURLs(in: $0) }) + extra {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, found[id] == nil, Validation.isBundleID(id),
                  bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true else { continue }
            let name = FileManager.default.displayName(atPath: url.path(percentEncoded: false))
            found[id] = MacApp(bundleID: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
        }
        return found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func appURLs(in folder: URL) -> [URL] {
        guard let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        return items.compactMap { item in
            guard let url = item as? URL else { return nil }
            if items.level >= 3 { items.skipDescendants() }
            return url.pathExtension == "app" ? url : nil
        }
    }

    /// Apps que podem estar fora das pastas habituais: Finder, Safari e as que estão abertas.
    @MainActor static func otherApps() -> [URL] {
        ["com.apple.finder", "com.apple.Safari"].compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            + NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleURL)
    }

    @concurrent static func renderIcon(of app: URL, size: Int) async -> Data? { icon(of: app, size: size) }

    /// PNG quadrado com `size` píxeis de lado.
    static func icon(of app: URL, size: Int) -> Data? {
        let side = min(max(size, 16), 1024)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        NSWorkspace.shared.icon(forFile: app.path(percentEncoded: false)).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        context.flushGraphics()
        return bitmap.representation(using: .png, properties: [:])
    }
}
#endif
