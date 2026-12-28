import Foundation
import PainelModel
import PainelStore
import PainelWidgets

/// Uma coisa que se pode juntar à página.
struct LibraryItem: Identifiable {
    enum Group: String, CaseIterable, Identifiable {
        case keys, widgets, apps, padApps, shortcuts
        var id: Self { self }
        /// Quase sempre se quer juntar uma app; sem a lista do Mac, começa-se pelas teclas.
        @MainActor static func initial(_ catalog: MacCatalog) -> Self { catalog.apps.isEmpty ? .keys : .apps }
        var title: String {
            switch self {
            case .keys: loc("Keys")
            case .widgets: loc("Widgets")
            case .apps: loc("Apps")
            case .padApps: loc("iPad Apps")
            case .shortcuts: loc("Shortcuts")
            }
        }
    }

    enum Payload {
        case tile(TileContent)
        /// Página nova dentro da atual, com a tecla que a abre.
        case folder
    }

    let id: String
    let group: Group
    let title: String
    let icon: TileIcon
    let payload: Payload
    var width = 1, height = 1
    var needsMac = true
}

enum TileLibrary {
    @MainActor static func items(store: DeckStore, page: UUID, catalog: MacCatalog) -> [LibraryItem] {
        let pages: [Page] = store.orderedPages().map { $0.page }
        func key(_ action: DeckAction, id: String, group: LibraryItem.Group = .keys, title: String? = nil) -> LibraryItem {
            let name = action.suggestedTitle(pages: pages), icon = action.suggestedIcon(pages: pages)
            return LibraryItem(id: id, group: group, title: title ?? name, icon: icon, payload: .tile(.key(KeyTile(title: name, icon: icon, action: action))), needsMac: !action.isLocal)
        }
        var items = [key(.none, id: "blank", title: loc("Blank Key"))]
        items.append(LibraryItem(id: "folder", group: .keys, title: loc("New Page Inside"), icon: .symbol("folder.badge.plus"), payload: .folder, needsMac: false))
        items += [ActionKind.website, .copyText, .sequence].map { key($0.newAction(page: nil), id: $0.rawValue) }
        items += MediaCommand.allCases.map { key(.media($0), id: "media.\($0.rawValue)") }
        items += [("up", VolumeCommand.up), ("down", .down), ("mute", .toggleMute), ("level", .set(0.5))].map { key(.volume($1), id: "volume.\($0)") }
        items += [ActionKind.micMute, .keepAwake, .screenshot, .screenSaver, .back].map { key($0.newAction(page: nil), id: $0.rawValue) }
        items += pages.filter { $0.id != page }.map { key(.openPage($0.id), id: "page.\($0.id)", title: loc("Open “\($0.name)”")) }
        items += WidgetKind.allCases.map {
            LibraryItem(id: "widget.\($0.rawValue)", group: .widgets, title: String(localized: $0.title), icon: .symbol($0.symbol), payload: .tile(.widget(WidgetTile(kind: $0))),
                        width: $0.defaultSize.width, height: $0.defaultSize.height, needsMac: $0.needsMac)
        }
        items += catalog.apps.map { key(.openApp(bundleID: $0.bundleID, name: $0.name), id: "app.\($0.bundleID)", group: .apps) }
        items += PadApp.all.map { app in
            let icon = app.icon(catalog)
            return LibraryItem(id: "pad.\(app.address)", group: .padApps, title: app.name, icon: icon, payload: .tile(.key(KeyTile(title: app.name, icon: icon, action: app.action))), needsMac: false)
        }
        items += catalog.shortcuts.map { key(.runShortcut(name: $0, input: nil), id: "shortcut.\($0)", group: .shortcuts) }
        return items
    }

    /// Junta o item à página. Devolve o id da tecla nova e se a página teve de ganhar linhas; `nil` se está cheia.
    @MainActor static func add(_ item: LibraryItem, store: DeckStore, page: UUID) -> (id: UUID, grew: Bool)? {
        switch item.payload {
        case .tile(let content): return store.add(content, to: page, width: item.width, height: item.height)
        case .folder:
            guard let parent = store.deck.pages.first(where: { $0.id == page }) else { return nil }
            let last = store.childPages(of: page).last?.order ?? 0
            let new = Page(name: loc("New Page"), icon: .symbol("folder"), parentID: page, order: last + 1, columns: parent.columns, rows: parent.rows, stamp: parent.stamp)
            store.upsert(new)
            guard let key = store.add(.key(KeyTile(title: new.name, icon: new.icon, action: .openPage(new.id))), to: page) else {
                store.deletePage(new.id)
                return nil
            }
            return key
        }
    }
}
