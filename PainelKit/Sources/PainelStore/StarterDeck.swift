import Foundation
import PainelModel

/// Painel inicial. Os identificadores e os `stamp` são fixos: quando o Mac e o iPad se ligam pela primeira vez,
/// os dois painéis iniciais são o mesmo e juntam-se sem duplicar. Mudar o que já existe obriga a aumentar `version`;
/// uma página nova é só para quem instala de novo (ver `retiringStandalonePage`).
enum StarterDeck {
    static let themeID = "nevoeiro"
    private static let version: UInt64 = 0
    private static let isPortuguese = Bundle.module.preferredLocalizations.first?.hasPrefix("pt") == true

    /// Um "aparelho" por língua: se os dois aparelhos usam línguas diferentes, fica uma só língua em todo o painel.
    static let device = id(page: 0, index: isPortuguese ? 2 : 1)
    private static let stamp = Stamp(counter: version, device: device)

    private static let home = id(page: 1, index: 0), media = id(page: 2, index: 0), work = id(page: 3, index: 0), focus = id(page: 4, index: 0)
    static let standalone = id(page: 6, index: 0)
    static let clockMark = id(page: 8, index: 0)

    static func make() -> Deck {
        let theme = ThemeSelection(themeID: themeID, followsSystem: true)
        return Deck(
            pages: [
                blankPage,
                Page(id: media, name: text("Media"), icon: .symbol("play.circle"), order: 2, stamp: stamp),
                Page(id: work, name: text("Work"), icon: .symbol("briefcase"), order: 3, stamp: stamp),
                Page(id: focus, name: text("Focus"), icon: .symbol("leaf"), order: 4, stamp: stamp),
                Page(id: standalone, name: text("No Mac Needed"), icon: .symbol("ipad"), order: 5, stamp: stamp),
            ],
            tiles: homeTiles + mediaTiles + workTiles + focusTiles + standaloneTiles,
            appearance: Appearance(pad: theme, mac: theme, stamp: stamp)
        ).normalized
    }

    static var blankPage: Page { Page(id: home, name: text("Home"), icon: .symbol("house"), order: 1, stamp: stamp) }

    static var recoveredPage: Page { Page(id: id(page: 7, index: 0), name: text("Recovered"), icon: .symbol("tray.full"), order: 1_000, stamp: stamp) }

    /// Um painel criado antes de haver a página sem Mac trata-a como apagada: ligar um aparelho acabado de instalar não a acrescenta.
    static func retiringStandalonePage(_ deck: Deck) -> Deck {
        guard deck.pages[id: standalone] == nil, deck.tombstones[standalone] == nil else { return deck }
        var deck = deck
        let deletion = Stamp(counter: version, device: id(page: 0, index: .max))
        for id in [standalone] + standaloneTiles.map(\.id) { deck.tombstones[id] = deletion }
        return deck
    }

    /// Títulos das teclas iniciais em todas as línguas da app.
    static let keyTitles = Set(Bundle.module.localizations.flatMap { language in
        let bundle = Bundle.module.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .module
        return $bundle.withValue(bundle) { make() }.tiles.compactMap { if case .key(let key) = $0.content { key.title } else { nil } }
    })

    // MARK: Páginas (6 × 4)

    private static var homeTiles: [Tile] {
        tiles(on: home, number: 1, [
            (0, 0, 2, 2, widget(.clock)),
            (2, 0, 2, 1, widget(.date)),
            (4, 0, 2, 2, widget(.nowPlaying)),
            (2, 1, 1, 1, screenshot),
            (3, 1, 1, 1, keepAwake),
            (0, 2, 1, 1, app("com.apple.Safari", "Safari")),
            (1, 2, 1, 1, app("com.apple.mail", "Mail")),
            (2, 2, 1, 1, app("com.apple.iCal", "Calendar")),
            (3, 2, 1, 1, app("com.apple.MobileSMS", "Messages")),
            (4, 2, 1, 1, notes),
            (5, 2, 1, 1, app("com.apple.finder", "Finder")),
            (0, 3, 1, 1, key("Media", "play.circle", .openPage(media))),
            (1, 3, 1, 1, key("Work", "briefcase", .openPage(work))),
            (2, 3, 1, 1, key("Focus", "leaf", .openPage(focus))),
            (3, 3, 1, 1, volumeDown),
            (4, 3, 1, 1, volumeUp),
            (5, 3, 1, 1, mute),
        ])
    }

    private static var mediaTiles: [Tile] {
        tiles(on: media, number: 2, [
            (0, 0, 4, 2, widget(.nowPlaying)),
            (4, 0, 2, 2, widget(.volume)),
            (0, 2, 1, 1, key("Previous", "backward.fill", .media(.previous))),
            (1, 2, 2, 1, key("Play/Pause", "playpause.fill", .media(.playPause))),
            (3, 2, 1, 1, key("Next", "forward.fill", .media(.next))),
            (4, 2, 1, 1, volumeDown),
            (5, 2, 1, 1, volumeUp),
            (0, 3, 1, 1, app("com.apple.Music", "Music")),
            (1, 3, 1, 1, app("com.apple.podcasts", "Podcasts")),
            (2, 3, 1, 1, app("com.apple.TV", "TV")),
            (3, 3, 1, 1, app("com.apple.Photos", "Photos")),
            (4, 3, 1, 1, screenSaver),
            (5, 3, 1, 1, mute),
        ])
    }

    private static var workTiles: [Tile] {
        tiles(on: work, number: 3, [
            (0, 0, 2, 1, widget(.frontApp)),
            (2, 0, 1, 1, widget(.cpu)),
            (3, 0, 1, 1, widget(.memory)),
            (4, 0, 2, 1, widget(.network)),
            (0, 1, 1, 1, app("com.apple.mail", "Mail")),
            (1, 1, 1, 1, app("com.apple.iCal", "Calendar")),
            (2, 1, 1, 1, reminders),
            (3, 1, 1, 1, notes),
            (4, 1, 1, 1, app("com.apple.FaceTime", "FaceTime")),
            (5, 1, 1, 1, app("com.apple.freeform", "Freeform")),
            (0, 2, 2, 2, widget(.note, [WidgetOption.text: text("Today’s three priorities\n1. \n2. \n3. ")])),
            (2, 2, 1, 1, key("Microphone", "mic.slash", .toggleMicMute)),
            (3, 2, 1, 1, mute),
            (4, 2, 1, 1, screenshot),
            (5, 2, 1, 1, keepAwake),
            (2, 3, 1, 1, key("Copy Reply", "doc.on.clipboard", .copyText(text("Thank you for your message. I’ll get back to you today.")))),
            (3, 3, 1, 1, app("com.apple.calculator", "Calculator")),
            (4, 3, 1, 1, app("com.apple.finder", "Finder")),
            (5, 3, 1, 1, app("com.apple.systempreferences", "System Settings")),
        ])
    }

    private static var focusTiles: [Tile] {
        tiles(on: focus, number: 4, [
            (0, 0, 3, 3, widget(.pomodoro, [WidgetOption.minutes: "25", WidgetOption.breakMinutes: "5"])),
            (3, 0, 3, 2, widget(.timer, [WidgetOption.minutes: "15"])),
            (3, 2, 1, 1, keepAwake),
            (4, 2, 1, 1, mute),
            (5, 2, 1, 1, screenSaver),
            (0, 3, 2, 1, key("Quiet Notes", "moon", .sequence([
                ActionStep(id: id(page: 5, index: 1), action: .volume(.set(0.2))),
                ActionStep(id: id(page: 5, index: 2), action: .openApp(bundleID: "com.apple.Notes", name: text("Notes"))),
            ]))),
            (2, 3, 1, 1, reminders),
            (3, 3, 3, 1, widget(.stopwatch)),
        ])
    }

    private static var standaloneTiles: [Tile] {
        tiles(on: standalone, number: 6, [
            (0, 0, 2, 2, widget(.clock)),
            (2, 0, 2, 2, widget(.weather)),
            (4, 0, 2, 2, widget(.timer, [WidgetOption.minutes: "10"])),
            (0, 2, 2, 2, widget(.note, [WidgetOption.text: text("Write here what you don’t want to forget.")])),
            (2, 2, 2, 2, widget(.agenda)),
            (4, 2, 2, 2, widget(.reminders)),
        ])
    }

    // MARK: Peças repetidas

    private static var notes: TileContent { app("com.apple.Notes", "Notes") }
    private static var reminders: TileContent { app("com.apple.reminders", "Reminders") }
    private static var screenshot: TileContent { key("Screenshot", "camera.viewfinder", .openScreenshotTool) }
    private static var keepAwake: TileContent { key("Stay Awake", "cup.and.saucer", .toggleKeepAwake) }
    private static var screenSaver: TileContent { key("Screen Saver", "sparkles.tv", .startScreenSaver) }
    private static var volumeDown: TileContent { key("Volume Down", "speaker.wave.1", .volume(.down)) }
    private static var volumeUp: TileContent { key("Volume Up", "speaker.wave.3", .volume(.up)) }
    private static var mute: TileContent { key("Mute", "speaker.slash", .volume(.toggleMute)) }

    @TaskLocal private static var bundle = Bundle.module

    private static func text(_ key: String.LocalizationValue) -> String { String(localized: key, bundle: bundle) }

    private static func key(_ title: String.LocalizationValue, _ symbol: String, _ action: DeckAction) -> TileContent {
        .key(KeyTile(title: text(title), icon: .symbol(symbol), action: action))
    }

    private static func app(_ bundleID: String, _ name: String.LocalizationValue) -> TileContent {
        .key(KeyTile(title: text(name), icon: .app(bundleID: bundleID), action: .openApp(bundleID: bundleID, name: text(name))))
    }

    private static func widget(_ kind: WidgetKind, _ options: [String: String] = [:]) -> TileContent {
        .widget(WidgetTile(kind: kind, options: options))
    }

    private static func tiles(on page: UUID, number: UInt8, _ items: [(column: Int, row: Int, width: Int, height: Int, content: TileContent)]) -> [Tile] {
        items.enumerated().map { index, item in
            Tile(id: id(page: number, index: UInt8(index + 1)), pageID: page,
                 frame: GridFrame(column: item.column, row: item.row, width: item.width, height: item.height), content: item.content, stamp: stamp)
        }
    }

    private static func id(page: UInt8, index: UInt8) -> UUID {
        UUID(uuid: (0xDE, 0xD1, 0x1A, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, page, index))
    }
}
