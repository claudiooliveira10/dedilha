import PainelModel
import PainelPanel
import PainelStore
import PainelThemes
import PainelWidgets
import SwiftUI

/// Edição de uma tecla ou widget. É um `Form` sem navegação própria: cabe num `.inspector`, numa coluna ou numa folha.
public struct TileInspector: View {
    let store: DeckStore
    let tileID: UUID
    let catalog: MacCatalog
    @State private var noRoom = false
    @State private var choosesApp = false

    public init(store: DeckStore, tileID: UUID, catalog: MacCatalog) {
        self.store = store; self.tileID = tileID; self.catalog = catalog
    }

    public var body: some View {
        // `tiles(on:)` e não `deck.tiles`: é a posição que se vê no painel.
        if let raw = store.deck.tiles.first(where: { $0.id == tileID }), let tile = store.tiles(on: raw.pageID).first(where: { $0.id == tileID }) {
            form(tile)
        } else {
            ContentUnavailableView(loc("Nothing Selected"), systemImage: "square.dashed", description: Text(loc("Choose a key or widget to edit it.")))
        }
    }

    private func form(_ tile: Tile) -> some View {
        Form {
            Section { TilePreview(store: store, tile: tile, catalog: catalog) }
            Section {
                if case .key(let key) = tile.content, case .openApp(let bundleID, _) = key.action, !bundleID.isEmpty {
                    Button(loc("Change App…"), systemImage: "arrow.left.arrow.right") { choosesApp = true }
                }
                Button(loc("Duplicate"), systemImage: "plus.square.on.square") { store.add(tile.content, to: tile.pageID, width: tile.frame.width, height: tile.frame.height) }
                Button(loc("Delete"), systemImage: "trash", role: .destructive) { store.deleteTile(tileID) }.tint(.red)
            }
            switch tile.content {
            case .key(let key):
                KeySections(key: Binding(get: { key }, set: { save(tile, .key($0)) }), store: store, catalog: catalog, page: tile.pageID)
            case .widget(let widget):
                let binding = Binding(get: { widget }, set: { save(tile, .widget($0)) })
                Section(String(localized: widget.kind.title)) {
                    if widget.kind.needsMac { Notice(text: loc("Shows information from the Mac, so it needs the connection."), symbol: "macbook", color: .secondary) }
                    WidgetFields(widget: binding, catalog: catalog)
                }
                Section { TintPicker(title: loc("Color"), hex: binding.tint) }
            }
            placement(tile)
        }
        .formStyle(.grouped)
        .onChange(of: tileID) { noRoom = false }
        .sheet(isPresented: $choosesApp) {
            AppPicker(catalog: catalog) { app in
                guard case .key(var key) = tile.content else { return }
                key.setAction(.openApp(bundleID: app.bundleID, name: app.name), pages: store.deck.pages)
                save(tile, .key(key))
            }
        }
    }

    private func save(_ tile: Tile, _ content: TileContent) {
        var tile = tile
        tile.content = content
        store.upsert(tile)
    }

    /// Alternativa a arrastar, também para o teclado e o VoiceOver.
    @ViewBuilder private func placement(_ tile: Tile) -> some View {
        if let page = store.deck.pages.first(where: { $0.id == tile.pageID }) {
            Section(loc("Size and Position")) {
                stepper(loc("Width"), tile, \.width, 1...max(1, page.columns - tile.frame.column))
                stepper(loc("Height"), tile, \.height, 1...max(1, page.rows - tile.frame.row))
                stepper(loc("Column"), tile, \.column, 1...max(1, page.columns - tile.frame.width + 1), offset: 1)
                stepper(loc("Row"), tile, \.row, 1...max(1, page.rows - tile.frame.height + 1), offset: 1)
                if noRoom { Notice(text: loc("There is no room for this. Move other keys or add a row to the page.")) }
            }
        }
    }

    /// `offset`: diferença entre o número que se mostra e o guardado. A coluna 0 é, para quem lê, a 1.
    private func stepper(_ title: String, _ tile: Tile, _ part: WritableKeyPath<GridFrame, Int>, _ range: ClosedRange<Int>, offset: Int = 0) -> some View {
        Stepper(value: Binding(get: { tile.frame[keyPath: part] + offset }, set: { new in
            var moved = tile
            moved.frame[keyPath: part] = new - offset
            store.upsert(moved)
            noRoom = store.tiles(on: tile.pageID).first { $0.id == tileID }?.frame != moved.frame
        }), in: range) { LabeledContent(title, value: (tile.frame[keyPath: part] + offset).formatted()) }
    }
}

private struct KeySections: View {
    @Binding var key: KeyTile
    let store: DeckStore
    let catalog: MacCatalog
    let page: UUID
    @State private var choosesIcon = false

    var body: some View {
        Section(loc("Key")) {
            NameField(title: loc("Title"), text: $key.title)
            Toggle(loc("Show Title"), isOn: $key.showsTitle)
            ChoiceRow(title: loc("Icon"), spokenValue: key.icon.spokenName(catalog), action: { choosesIcon = true }) { IconThumb(icon: key.icon, catalog: catalog, side: 24) }
        }
        Section(loc("Action")) {
            ActionFields(action: Binding(get: { key.action }, set: { key.setAction($0, pages: store.deck.pages) }), store: store, catalog: catalog, page: page)
        }
        Section { TintPicker(title: loc("Color"), hex: $key.tint) }
        .sheet(isPresented: $choosesIcon) { IconPicker(catalog: catalog, icon: $key.icon) }
    }
}

/// A tecla ou widget tal como fica no painel, com o tema deste aparelho.
private struct TilePreview: View {
    let store: DeckStore
    let tile: Tile
    let catalog: MacCatalog
    @Environment(WidgetData.self) private var data: WidgetData?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let theme = resolveTheme(store.deck.appearance[.current], custom: store.deck.customThemes, scheme: scheme, increasedContrast: contrast == .increased)
        // Desenha-se no tamanho que teria no painel e reduz-se: um widget grande não cabe numa miniatura.
        let real = CGSize(width: 120 * CGFloat(tile.frame.width) - 14, height: 120 * CGFloat(tile.frame.height) - 14)
        let scale = min(1, 230 / real.width, 130 / real.height)
        content
            .frame(width: real.width, height: real.height)
            .scaleEffect(scale)
            .frame(width: real.width * scale, height: real.height * scale)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background { PanelBackground() }
            .clipShape(.rect(cornerRadius: 12))
            .environment(\.panelTheme, theme)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .listRowInsets(EdgeInsets())
    }

    @ViewBuilder private var content: some View {
        switch tile.content {
        case .key(let key): KeySample(key: key, image: catalog.image)
        case .widget(let widget):
            if data != nil {
                WidgetView(tile: widget, size: tile.frame, id: tile.id)
            } else {
                Image(systemName: widget.kind.symbol).font(.system(size: 34)).modifier(TileSurface(tint: widget.tint))
            }
        }
    }
}
