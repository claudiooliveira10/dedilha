import Foundation
import PainelModel
import PainelStore
import PainelThemes
import SwiftUI
import Testing
@testable import PainelEditor
#if os(macOS)
import AppKit
#endif

@Suite struct IconTests {
    @Test func symbolsAreManyAndUnique() {
        let names = SymbolLibrary.shared.categories.flatMap(\.symbols)
        #expect(names.count > 1_000)
        #expect(Set(names).count == names.count)
    }

    #if os(macOS)
    @Test func symbolsExist() {
        for name in SymbolLibrary.shared.categories.flatMap(\.symbols) + ActionKind.allCases.map(\.symbol) {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }

    /// Este Mac pode ter símbolos mais novos do que a versão mínima da app: confirma em que versão apareceu cada um.
    @Test func symbolsExistInMinimumSystem() throws {
        let url = URL(filePath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist")
        let list = try #require(NSDictionary(contentsOf: url))
        let years = try #require(list["symbols"] as? [String: String]), releases = try #require(list["year_to_release"] as? [String: [String: String]])
        for name in SymbolLibrary.shared.categories.flatMap(\.symbols) {
            let release = try #require(years[name].flatMap { releases[$0] }, "\(name)")
            for system in ["iOS", "macOS"] { #expect(try #require(release[system].flatMap(Double.init)) <= 26, "\(name)") }
        }
    }
    #endif

    @Test(arguments: [("casa", "house"), ("musica", "music.note"), ("Música", "music.note"), ("lock", "lock.fill"), ("coffee", "cup.and.saucer"), ("envel", "envelope"), ("impr", "printer")])
    func searchFinds(query: String, symbol: String) {
        #expect(SymbolLibrary.shared.search(query).flatMap(\.symbols).contains(symbol))
    }

    @Test func searchNarrows() {
        let cars = SymbolLibrary.shared.search("carro").flatMap(\.symbols)
        #expect(cars.contains("car") && !cars.contains("carrot") && !cars.contains("cart"))
        #expect(SymbolLibrary.shared.search("lock shield").flatMap(\.symbols).allSatisfy { $0.contains("lock") && $0.contains("shield") })
        #expect(SymbolLibrary.shared.search("xyzxyz").isEmpty)
    }

    @Test func everySymbolHasAPortugueseName() {
        let library = SymbolLibrary.shared, all = library.categories.flatMap(\.symbols)
        let names = all.map { library.name(of: $0, portuguese: true) }
        for (symbol, name) in zip(all, names) { #expect(name != symbol.replacing(".", with: " "), "\(symbol)") }
        #expect(Set(names).count == names.count)
        #expect(library.name(of: "bell.slash.fill", portuguese: true) == "Sino, com traço, a cheio")
        #expect(library.name(of: "nao.existe", portuguese: true) == "nao existe")
        #expect(library.name(of: "bell.slash", portuguese: false) == "bell slash")
    }

    @Test func emoji() {
        let all = EmojiLibrary.groups.flatMap(\.emoji)
        #expect(Set(all).count == all.count)
        for text in all { #expect(text.count == 1 && EmojiLibrary.emoji(in: text) == text, "\(text)") }
        #expect(EmojiLibrary.emoji(in: "7 # a") == nil)
        #expect(EmojiLibrary.emoji(in: "olá 👩‍👩‍👧 x") == "👩‍👩‍👧")
        #expect(EmojiLibrary.emoji(in: "7️⃣") == "7️⃣")
    }
}

@Suite struct ActionTests {
    private let page = Page(name: "Jogos", icon: .emoji("🎮"), order: 1, stamp: Stamp(counter: 1, device: UUID()))

    @Test func everyKindMakesItsAction() {
        for kind in ActionKind.allCases { #expect(ActionKind(kind.newAction(page: page.id)) == kind) }
        #expect(Set(ActionKind.groups.joined()) == Set(ActionKind.allCases))
        #expect(Set(ActionKind.stepGroups.joined()).isDisjoint(with: [.none, .page, .back, .sequence]))
    }

    @Test func incompleteActionsSaySo() {
        for kind in [ActionKind.app, .website, .shortcut, .copyText, .sequence] { #expect(kind.newAction(page: nil).problem(pages: []) != nil, "\(kind)") }
        for kind in [ActionKind.none, .media, .volume, .micMute, .keepAwake, .screenshot, .screenSaver, .back] { #expect(kind.newAction(page: nil).problem(pages: []) == nil, "\(kind)") }
        #expect(DeckAction.openPage(page.id).problem(pages: [page]) == nil)
        #expect(DeckAction.openPage(UUID()).problem(pages: [page]) != nil)
        #expect(DeckAction.sequence([ActionStep(action: .toggleMicMute), ActionStep(action: .openURL("nada"))]).problem(pages: [])?.contains("2") == true)
    }

    @Test func titleAndIconFollowUntilEdited() {
        var key = KeyTile(title: DeckAction.none.suggestedTitle(pages: []), icon: DeckAction.none.suggestedIcon(pages: []), action: .none)
        key.setAction(.openApp(bundleID: "com.apple.Notes", name: "Notas"), pages: [])
        #expect(key.title == "Notas" && key.icon == .app(bundleID: "com.apple.Notes"))
        key.setAction(.openPage(page.id), pages: [page])
        #expect(key.title == "Jogos" && key.icon == .emoji("🎮"))
        key.title = "Meu"
        key.setAction(.openURL("https://www.exemplo.pt/a"), pages: [page])
        #expect(key.title == "Meu" && key.icon == .symbol("globe"))
        key.icon = .symbol("star")
        key.setAction(.media(.next), pages: [page])
        #expect(key.title == "Meu" && key.icon == .symbol("star"))
    }

    @Test func timeZonesAreFoundInTheUsersLanguage() throws {
        let zones = ZoneChoice.list(locale: Locale(identifier: "pt_PT"))
        #expect(Set(zones.map(\.city)).count == zones.count)
        for (search, id) in [("Lisboa", "Europe/Lisbon"), ("Londres", "Europe/London"), ("nova iorque", "America/New_York"), ("Tóquio", "Asia/Tokyo"), ("Zurique", "Europe/Zurich"),
                             ("Berlim", "Europe/Berlin"), ("sao paulo", "America/Sao_Paulo"), ("New York", "America/New_York"), ("Xangai", "Asia/Shanghai"), ("Montreal", "America/Toronto")] {
            #expect(zones.contains { $0.id == id && $0.matches(search) }, "\(search)")
        }
        #expect(try #require(TimeZone(identifier: "America/Sao_Paulo")).city(locale: Locale(identifier: "pt_PT")) == "São Paulo")
    }

    @Test(arguments: [("exemplo.pt", "https://exemplo.pt", LinkCheck.ready), (" http://a.pt/x ", "http://a.pt/x", .ready), ("localhost:8080/a", "https://localhost:8080/a", .ready),
                      ("mailto:a@b.pt", "mailto:a@b.pt", .ready), ("spotify:track:1", "spotify:track:1", .needsConfirmation), ("things:///add", "things:///add", .needsConfirmation),
                      ("javascript:alert(1)", "javascript:alert(1)", .forbidden), ("FILE:///etc", "FILE:///etc", .forbidden), ("https://", "https://", .invalid), ("", "", .empty)])
    func links(typed: String, stored: String, check: LinkCheck) {
        #expect(LinkCheck.normalised(typed) == stored)
        #expect(LinkCheck(stored) == check)
    }
}

@MainActor @Suite struct StoreTests {
    private let store = DeckStore.demo()

    @Test func starterKeysTakeTheNameAndIconOfTheNewApp() {
        let keys = store.deck.tiles.compactMap { if case .key(let key) = $0.content { key } else { nil } }
        for var key in keys {
            let before = key.title
            key.setAction(.openApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack"), pages: store.deck.pages)
            #expect(key.title == "Slack" && key.icon == .app(bundleID: "com.tinyspeck.slackmacgap"), "\(before)")
        }
    }

    @Test func starterNameStaysWhileTheKeyDoesTheSame() {
        for case .key(var key) in store.deck.tiles.map(\.content) {
            let (title, icon) = (key.title, key.icon)
            switch key.action {
            case .sequence(let steps): key.setAction(.sequence(steps + [ActionStep(action: .toggleMicMute)]), pages: store.deck.pages)
            case .copyText: key.setAction(.copyText("Outro"), pages: store.deck.pages)
            default: continue
            }
            #expect(key.title == title && key.icon == icon)
        }
    }

    @Test func movesPagesBothWays() {
        let start = store.rootPages().map(\.id)
        store.movePage(store.rootPages()[3], by: -1)
        #expect(store.rootPages().prefix(4).map(\.id) == [start[0], start[1], start[3], start[2]])
        store.movePage(store.rootPages()[0], by: 1)
        #expect(store.rootPages().prefix(4).map(\.id) == [start[1], start[0], start[3], start[2]])
        store.movePage(store.rootPages()[0], by: -1)
        #expect(store.rootPages().first?.id == start[1])
    }

    @Test func movesPagesWithEqualOrder() {
        for var page in store.rootPages() { page.order = 5; store.upsert(page) }
        let start = store.rootPages().map(\.id)
        store.movePage(store.rootPages()[1], by: 1)
        #expect(store.rootPages().prefix(4).map(\.id) == [start[0], start[2], start[1], start[3]])
    }

    @Test func fullPageGrowsAndSaysSo() throws {
        let page = store.rootPages()[0], before = store.tiles(on: page.id)
        #expect(store.freeFrame(on: page.id, width: 1, height: 1) == nil)
        let item = try #require(TileLibrary.items(store: store, page: page.id, catalog: MacCatalog()).first { $0.id == "widget.weather" })
        let added = try #require(TileLibrary.add(item, store: store, page: page.id))
        #expect(added.grew)
        let after = store.tiles(on: page.id)
        #expect(after.count == before.count + 1)
        #expect(before.allSatisfy { old in after.first { $0.id == old.id }?.frame == old.frame })
        #expect(after.first { $0.id == added.id }?.frame.width == 3)
    }

    @Test func fullPageAddsNothingAndSaysSo() throws {
        let page = Page(name: "Cheia", icon: .symbol("square"), order: 9, columns: 1, rows: 1, stamp: Stamp(counter: 0, device: store.device))
        store.upsert(page)
        for _ in 0..<100 { #expect(store.add(.key(KeyTile(title: "", icon: .symbol("square"), action: .none)), to: page.id) != nil) }
        let pages = store.deck.pages.count
        for id in ["blank", "folder"] {
            let item = try #require(TileLibrary.items(store: store, page: page.id, catalog: MacCatalog()).first { $0.id == id })
            #expect(TileLibrary.add(item, store: store, page: page.id) == nil)
        }
        #expect(store.tiles(on: page.id).count == 100 && store.deck.pages.count == pages)
    }

    @Test func folderOpensItsPage() throws {
        let page = store.rootPages()[1]
        let item = try #require(TileLibrary.items(store: store, page: page.id, catalog: MacCatalog()).first { $0.id == "folder" })
        let id = try #require(TileLibrary.add(item, store: store, page: page.id)).id
        let child = try #require(store.childPages(of: page.id).first)
        guard case .key(let key) = store.deck.tiles.first(where: { $0.id == id })?.content else { Issue.record("sem tecla"); return }
        #expect(key.action == .openPage(child.id))
        #expect(store.orderedPages().first { $0.page.id == child.id }?.depth == 1)
        // A página e a tecla são duas edições.
        store.undo()
        store.undo()
        #expect(store.childPages(of: page.id).isEmpty)
    }

    @Test func libraryCoversEverything() {
        let page = store.rootPages()[0].id
        let catalog = MacCatalog(apps: [MacApp(bundleID: "a.b", name: "App")], shortcuts: ["Um"])
        let items = TileLibrary.items(store: store, page: page, catalog: catalog)
        #expect(Set(items.map(\.id)).count == items.count)
        #expect(items.count { $0.group == .widgets } == WidgetKind.allCases.count)
        let kinds = Set(items.compactMap { if case .tile(.key(let key)) = $0.payload { ActionKind(key.action) } else { nil } })
        #expect(kinds == Set(ActionKind.allCases))
    }

    @Test func iPadAppsNeedNoMac() throws {
        let apps = PadApp.all
        #expect(Set(apps.map(\.address)).count == apps.count)
        for app in apps {
            #expect(URL(string: app.address)?.scheme != nil && app.action.isLocal && app.action.problem(pages: []) == nil, "\(app.name)")
            #expect(NSImage(systemSymbolName: app.symbol, accessibilityDescription: nil) != nil, "\(app.symbol)")
        }
        // O ícone verdadeiro só quando o Mac o tem.
        let mail = try #require(PadApp.named("message://"))
        #expect(mail.icon(MacCatalog()) == .symbol("envelope"))
        #expect(mail.icon(MacCatalog(apps: [MacApp(bundleID: "com.apple.mail", name: "Mail")])) == .app(bundleID: "com.apple.mail"))
        #expect(DeckAction.openOnPad(address: "", name: "").problem(pages: []) != nil)
        #expect(DeckAction.openOnPad(address: "javascript:1", name: "").problem(pages: []) != nil)
    }

    @Test func libraryOpensOnAppsWhenThereAreAny() {
        #expect(LibraryItem.Group.initial(MacCatalog()) == .keys)
        #expect(LibraryItem.Group.initial(MacCatalog(apps: [MacApp(bundleID: "a.b", name: "App")])) == .apps)
    }

    @Test func deletingAnEmptyPageCountsNothing() {
        for pages in [1, 3] {
            #expect(!PageInspector.deletionMessage(pages: pages, items: 0).contains("0"))
            #expect(PageInspector.deletionMessage(pages: pages, items: 12).contains("12"))
        }
    }

    @Test func linkedThemesChangeTogether() {
        var appearance = store.deck.appearance
        appearance[.mac].themeID = "azulejo"
        #expect(appearance.pad.themeID == "azulejo" && appearance.mac.themeID == "azulejo")
        appearance.linked = false
        appearance[.mac].themeID = "aurora"
        #expect(appearance[.pad].themeID == "azulejo" && appearance[.mac].themeID == "aurora")
    }
}

@Suite struct ThemeTests {
    @Test func includedThemesHaveNoIssues() {
        for theme in ThemeCatalog.shared.themes { #expect(theme.palette.issues.isEmpty, "\(theme.id)") }
    }

    @Test func illegibleColoursAreReportedAndFixed() throws {
        var palette = ThemeCatalog.shared.themes[0].palette
        palette.text = palette.key
        palette.border = palette.background
        let issues = palette.issues
        #expect(Set(issues.map(\.role)) == [.text, .border])
        #expect(try #require(issues.first { $0.role == .text }?.ratio) < 1.5)
        #expect(palette.corrected().issues.isEmpty)
        palette.key2 = "#000000"; palette.key = "#FFFFFF"
        #expect(palette.issues.contains { $0.role == .key2 && $0.ratio == nil })
    }

    @Test func themesSurviveSharing() throws {
        var theme = ThemeCatalog.shared.themes[7]
        theme.name = "A/B: ç"
        let file = ThemeFile(theme: theme)
        #expect(file.fileName == "A-B- ç.json")
        #expect(try ThemeFile.decode(file.encoded()) == theme)
    }

    @Test func badThemeFilesAreRefused() throws {
        #expect(throws: ThemeFileError.self) { try ThemeFile.decode(Data("{}".utf8)) }
        #expect(throws: ThemeFileError.self) { try ThemeFile.decode(Data(repeating: 32, count: 200_000)) }
        var text = String(decoding: try ThemeFile(theme: ThemeCatalog.shared.themes[0]).encoded(), as: UTF8.self)
        text = text.replacing("\"version\" : 1", with: "\"version\" : 9")
        #expect(throws: ThemeFileError.newerVersion) { try ThemeFile.decode(Data(text.utf8)) }
        var broken = ThemeCatalog.shared.themes[0]
        broken.palette.text = "vermelho"
        #expect(try ThemeFile.decode(ThemeFile(theme: broken).encoded()).palette.issues.isEmpty)
    }

    @Test func copiesStandAlone() {
        let original = ThemeCatalog.shared.themes[0], copy = original.copy(named: "Meu", stamp: Stamp(counter: 1, device: UUID()))
        #expect(copy.theme.id == copy.id.uuidString && copy.theme.displayName == "Meu")
        #expect(copy.theme.partnerID == original.partnerID && copy.theme.palette == original.palette)
    }

    @Test(arguments: [ColorScheme.light, .dark]) func theChosenThemeIsTheOneThatAppears(scheme: ColorScheme) {
        for theme in ThemeCatalog.shared.themes {
            var selection = ThemeSelection(themeID: "nevoeiro", followsSystem: true)
            selection.choose(theme, id: theme.id, in: scheme)
            #expect(resolveTheme(selection, custom: [], scheme: scheme, increasedContrast: false).theme.id == theme.id)
            #expect(selection.followsSystem == (theme.character == (scheme == .dark ? .escuro : .claro)))
        }
    }

    @Test func anotherThemeComesAsShownButKeepsPanelSettings() throws {
        let theme = try #require(ThemeCatalog.shared.theme(id: "fosforo-verde"))
        var selection = ThemeSelection(themeID: "porcelana")
        selection.overrides.accent = "#F2B705"; selection.overrides.shape = .onda; selection.overrides.spacing = 1.2; selection.overrides.soundEnabled = false
        var same = selection
        same.choose(theme, id: "porcelana", in: .dark)
        #expect(same.overrides == selection.overrides)
        selection.choose(theme, id: theme.id, in: .dark)
        #expect(resolveTheme(selection, custom: [], scheme: .dark, increasedContrast: false).theme.palette == theme.palette)
        #expect(selection.overrides.shape == nil && selection.overrides.spacing == 1.2 && selection.overrides.soundEnabled == false)
    }

    @Test func filters() {
        let all = ThemeCatalog.shared.themes
        #expect(all.filter { ThemeFilter().matches($0) }.count == 90)
        #expect(all.filter { ThemeFilter(character: .escuro).matches($0) }.allSatisfy { $0.character == .escuro })
        #expect(all.filter { ThemeFilter(search: "azul").matches($0) }.map(\.id) == ["azulejo"])
        let family = ThemeCatalog.shared.families[0]
        #expect(all.filter { $0.family == family.id && ThemeFilter(search: family.title).matches($0, family: family) }.count == 6)
    }

    @Test(arguments: ["#000000", "#FFFFFF", "#C62828", "#0A0B0C", "#7F8081"]) func colourRoundTrip(hex: String) throws {
        #expect(try #require(Color(hex: hex)).hex == hex)
    }
}


@Suite struct TranslationTests {
    private let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/PainelEditor").standardizedFileURL

    private struct Strings: Decodable {
        struct Entry: Decodable { let localizations: [String: Ignored] }
        struct Ignored: Decodable { init(from decoder: any Decoder) {} }
        let strings: [String: Entry]
    }

    @Test func everyTextIsTranslated() throws {
        let table = try JSONDecoder().decode(Strings.self, from: Data(contentsOf: folder.appending(path: "Resources/Localizable.xcstrings"))).strings
        for (key, entry) in table { #expect(entry.localizations["pt-PT"] != nil, "\(key)") }

        // Compara só o texto fixo: os valores inseridos aparecem como %@ ou %lld na tabela.
        let known = Set(table.keys.map { $0.replacing("%lld", with: "%@") })
        var used = 0
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            for match in try String(contentsOf: file, encoding: .utf8).matches(of: /\bloc\("((?:\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)|[^"\\])*)"\)/) {
                let key = match.1.replacing(/\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)/, with: "%@")
                #expect(known.contains(String(key)), "\(file.lastPathComponent): \(key)")
                used += 1
            }
        }
        #expect(used > 200)
    }

    @Test func themeOptionsAreTranslated() throws {
        let table = try JSONDecoder().decode(Strings.self, from: Data(contentsOf: folder.appending(path: "Resources/Localizable.xcstrings"))).strings
        func check<Option: ThemeOption>(_: Option.Type) { for option in Option.allCases { #expect(table["\(Option.group).\(option.rawValue)"] != nil, "\(option)") } }
        check(KeyShape.self); check(SurfaceMaterial.self); check(BackgroundPattern.self); check(BorderStyle.self); check(DepthStyle.self)
        check(TypeStyle.self); check(PressMotion.self); check(KeySound.self); check(HapticStyle.self)
        for category in SymbolLibrary.shared.categories { #expect(table["symbols.\(category.id)"] != nil) }
        for group in EmojiLibrary.groups { #expect(table["emoji.\(group.id)"] != nil) }
    }
}
