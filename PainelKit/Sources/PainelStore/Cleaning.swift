import Foundation
import PainelModel

/// Limites para dados que vêm de fora (outro aparelho ou ficheiro). Largos o bastante para nunca se notarem no uso normal.
enum Limits {
    static let columns = 1...12
    static let rows = 1...100
    static let pages = 200
    static let tilesPerPage = 300
    static let levels = 20
    static let tileSide = 1...12
    static let name = 200
    static let text = 20_000
    static let url = 8_192
    static let steps = 50
    static let nesting = 3
    static let delay = 0.0...60.0
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

private extension Double {
    func finite(or fallback: Double) -> Double { isFinite ? self : fallback }
}

private extension String {
    /// Corta por bytes: um só "carácter" pode trazer milhares de acentos combinados.
    func limited(to bytes: Int) -> String {
        guard utf8.count > bytes else { return self }
        var result = String.UnicodeScalarView(), used = 0
        for scalar in unicodeScalars {
            used += UTF8.width(scalar)
            if used > bytes { break }
            result.append(scalar)
        }
        return String(result)
    }

    var isHexColor: Bool {
        let bytes = Array(utf8)
        return bytes.count == 7 && bytes[0] == UInt8(ascii: "#") && self.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    var asHexColor: String? { isHexColor ? self : nil }
}

extension Page {
    var cleaned: Page {
        var page = self
        page.name = name.limited(to: Limits.name)
        page.icon = icon.cleaned
        page.order = order.finite(or: 0)
        page.columns = columns.clamped(to: Limits.columns)
        page.rows = rows.clamped(to: Limits.rows)
        page.autoShowBundleIDs = autoShowBundleIDs.prefix(Limits.steps).map { $0.limited(to: Limits.name) }
        return page
    }
}

extension Tile {
    var cleaned: Tile {
        var tile = self
        tile.frame = GridFrame(
            column: frame.column.clamped(to: 0...Limits.columns.upperBound - 1), row: frame.row.clamped(to: 0...Limits.rows.upperBound - 1),
            width: frame.width.clamped(to: Limits.tileSide), height: frame.height.clamped(to: Limits.tileSide))
        switch content {
        case .key(var key):
            key.title = key.title.limited(to: Limits.name)
            key.icon = key.icon.cleaned
            key.tint = key.tint?.asHexColor
            key.action = key.action.cleaned(nesting: Limits.nesting)
            tile.content = .key(key)
        case .widget(var widget):
            widget.variant = widget.variant.clamped(to: 0...99)
            widget.tint = widget.tint?.asHexColor
            widget.options = Dictionary(widget.options.sorted { $0.key < $1.key }.prefix(Limits.steps)
                .map { ($0.key.limited(to: Limits.name), $0.value.limited(to: Limits.text)) }, uniquingKeysWith: { first, _ in first })
            tile.content = .widget(widget)
        }
        return tile
    }
}

extension TileIcon {
    var cleaned: TileIcon {
        switch self {
        case .symbol(let name): .symbol(name.limited(to: Limits.name))
        case .emoji(let text): .emoji(text.limited(to: Limits.name))
        case .app(let bundleID): .app(bundleID: bundleID.limited(to: Limits.name))
        case .image(let assetID): AssetStore.isImageID(assetID) ? self : .symbol("photo")
        }
    }
}

extension DeckAction {
    func cleaned(nesting: Int) -> DeckAction {
        switch self {
        case .openApp(let bundleID, let name):
            return .openApp(bundleID: bundleID.limited(to: Limits.name), name: name.limited(to: Limits.name))
        case .openURL(let url):
            return .openURL(url.limited(to: Limits.url))
        case .openOnPad(let address, let name):
            return .openOnPad(address: address.limited(to: Limits.url), name: name.limited(to: Limits.name))
        case .runShortcut(let name, let input):
            return .runShortcut(name: name.limited(to: Limits.name), input: input?.limited(to: Limits.text))
        case .copyText(let text):
            return .copyText(text.limited(to: Limits.text))
        case .volume(.set(let level)):
            return .volume(.set(level.finite(or: 0).clamped(to: 0...1)))
        case .sequence(let steps):
            guard nesting > 0 else { return .none }
            return .sequence(steps.prefix(Limits.steps).map {
                ActionStep(id: $0.id, action: $0.action.cleaned(nesting: nesting - 1), delayAfter: $0.delayAfter.finite(or: 0).clamped(to: Limits.delay))
            })
        case .none, .media, .volume, .toggleMicMute, .toggleKeepAwake, .openScreenshotTool, .startScreenSaver, .openPage, .goBack:
            return self
        }
    }
}

extension Appearance {
    var cleaned: Appearance {
        var appearance = self
        appearance.pad = pad.cleaned
        appearance.mac = mac.cleaned
        return appearance
    }
}

extension ThemeSelection {
    var cleaned: ThemeSelection {
        var selection = self
        selection.themeID = themeID.limited(to: Limits.name)
        selection.overrides.accent = overrides.accent?.asHexColor
        selection.overrides.spacing = overrides.spacing.finite(or: 1).clamped(to: 0.5...2)
        return selection
    }
}

extension CustomTheme {
    var cleaned: CustomTheme {
        var custom = self
        custom.theme.id = theme.id.limited(to: Limits.name)
        custom.theme.name = theme.name.limited(to: Limits.name)
        custom.theme.family = theme.family.limited(to: Limits.name)
        custom.theme.partnerID = theme.partnerID?.limited(to: Limits.name)
        if !theme.palette.isValid { custom.theme.palette.makeLegible() }
        return custom
    }
}

private extension ThemePalette {
    var isValid: Bool {
        [background, background2, key, key2, border, text, text2, accent, onAccent, textOnBackground].allSatisfy(\.isHexColor)
    }

    /// Substitui por inteiro uma paleta estragada: trocar só uma cor podia deixar texto ilegível.
    mutating func makeLegible() {
        background = "#FFFFFF"; background2 = "#F2F2F2"; key = "#FFFFFF"; key2 = "#F2F2F2"; border = "#1A1A1A"
        text = "#000000"; text2 = "#333333"; accent = "#003E9C"; onAccent = "#FFFFFF"; textOnBackground = "#000000"
    }
}
