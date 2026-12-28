import Foundation
import PainelModel
import Testing
@testable import PainelStore
#if os(macOS)
import AppKit
#endif

@MainActor @Suite struct StarterTests {
    @Test func layoutIsExactlyAsDesigned() {
        let deck = StarterDeck.make()
        #expect(deck.pages.count == 5 && deck.pages.last?.id == DeckStore.standalonePageID && deck.laidOut == deck)
        #expect(Set(deck.tiles.map(\.id)).count == deck.tiles.count)
        for page in deck.pages {
            let area = deck.tiles.filter { $0.pageID == page.id }.reduce(0) { $0 + $1.frame.width * $1.frame.height }
            #expect(area == page.columns * page.rows, "\(page.name) tem buracos")
        }
    }

    @Test func twoFreshDevicesPairWithoutDuplicatesEvenInDifferentLanguages() {
        let english = StarterDeck.make()
        var portuguese = english
        let other = Stamp(counter: 0, device: uuid(255))
        for index in portuguese.pages.indices { portuguese.pages[index].name += " PT"; portuguese.pages[index].stamp = other }
        for index in portuguese.tiles.indices { portuguese.tiles[index].stamp = other }
        let a = makeStore(english, device: 200), b = makeStore(portuguese, device: 201)
        a.merge(portuguese); b.merge(english)
        #expect(a.deck == b.deck && a.deck.pages.count == 5 && a.deck.tiles.count == english.tiles.count)
        #expect(Set(a.deck.pages.map { $0.name.hasSuffix(" PT") }).count == 1)
    }

    @Test func standalonePageNeedsNoMac() {
        let tiles = StarterDeck.make().tiles.filter { $0.pageID == DeckStore.standalonePageID }
        let kinds = tiles.compactMap { if case .widget(let widget) = $0.content { widget.kind } else { nil } }
        #expect(Set(kinds) == [.clock, .weather, .timer, .note, .agenda, .reminders] && kinds.count == tiles.count)
    }

    @Test func starterTitlesAreKnownInBothLanguages() {
        for title in ["Screenshot", "Captura", "Play/Pause", "Tocar/Pausa", "Subir volume", "Quiet Notes", "Notas em sossego"] {
            #expect(DeckStore.isStarterTitle(title), "\(title)")
        }
        #expect(!DeckStore.isStarterTitle("Slack") && !DeckStore.isStarterTitle(""))
    }

    @Test func demoIsEditable() {
        let demo = DeckStore.demo()
        demo.deleteTile(demo.deck.tiles[0].id)
        #expect(demo.canUndo)
    }

    @Test func everyTextHasPortuguese() throws {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/PainelStore/Resources/Localizable.xcstrings")
        let strings = (try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any])["strings"] as! [String: [String: Any]]
        for (key, entry) in strings { #expect((entry["localizations"] as? [String: Any])?["pt-PT"] != nil, "\(key)") }
        let sources = url.deletingLastPathComponent().deletingLastPathComponent()
        let starter = try String(contentsOf: sources.appending(path: "StarterDeck.swift"), encoding: .utf8)
        for match in starter.matches(of: /(?:text|key)\("([^"]+)"|app\("[^"]+", "([^"]+)"/) {
            let key = String(match.1 ?? match.2 ?? "").replacing(#"\n"#, with: "\n")
            #expect(strings[key] != nil, "falta: \(key)")
        }
    }

    #if os(macOS)
    @Test func symbolsAndAppsExist() {
        let deck = StarterDeck.make()
        let icons = deck.pages.map(\.icon) + deck.tiles.compactMap { if case .key(let key) = $0.content { key.icon } else { nil } }
        for case .symbol(let name) in icons { #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)") }
        for tile in deck.tiles {
            guard case .key(let key) = tile.content, case .openApp(let bundleID, _) = key.action else { continue }
            #expect(NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil, "\(bundleID)")
        }
    }
    #endif
}
