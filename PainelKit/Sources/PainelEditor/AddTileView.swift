import PainelModel
import PainelStore
import SwiftUI

/// Biblioteca de teclas e widgets. Traz a sua navegação: apresentar numa folha, num popover ou numa janela.
public struct AddTileView: View {
    let store: DeckStore
    let pageID: UUID
    let catalog: MacCatalog
    let onAdd: (UUID) -> Void

    @State private var group: LibraryItem.Group
    @State private var search = ""
    /// `item` é `nil` se não se juntou nada, e o texto diz porquê.
    @State private var added: (item: String?, text: String)?

    /// `onAdd` recebe o id da tecla nova, por exemplo para a selecionar.
    public init(store: DeckStore, pageID: UUID, catalog: MacCatalog, onAdd: @escaping (UUID) -> Void = { _ in }) {
        self.store = store; self.pageID = pageID; self.catalog = catalog; self.onAdd = onAdd
        _group = State(initialValue: .initial(catalog))
    }

    public var body: some View {
        SheetFrame(title: loc("Add to Page"), search: $search) {
            VStack(spacing: 0) {
                if search.isEmpty {
                    Picker(loc("Kind"), selection: $group) { ForEach(LibraryItem.Group.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                }
                grid
            }
            .searchable(text: $search, prompt: loc("Search keys, widgets and apps"))
            .safeAreaInset(edge: .bottom) {
                if let added {
                    Label(added.text, systemImage: added.item == nil ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .floatingSurface()
                        .padding(.bottom, 10)
                        .transition(.opacity)
                }
            }
            .task(id: added?.text) {
                guard added != nil else { return }
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { withAnimation { added = nil } }
            }
            .task { if catalog.apps.isEmpty { catalog.refresh() } }
        }
    }

    private var grid: some View {
        let all = TileLibrary.items(store: store, page: pageID, catalog: catalog)
        let shown = search.isEmpty ? all.filter { $0.group == group } : all.filter { $0.title.localizedStandardContains(search) }
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 200), spacing: 10)], spacing: 10) {
                ForEach(shown) { item in card(item) }
            }
            .padding([.horizontal, .bottom])
            .padding(.top, 6)
        }
        .overlay {
            if shown.isEmpty {
                if !search.isEmpty { ContentUnavailableView.search(text: search) } else { MissingFromMac(catalog: catalog, what: group == .apps ? .apps : .shortcuts) }
            }
        }
    }

    private func card(_ item: LibraryItem) -> some View {
        Button { add(item) } label: {
            VStack(spacing: 8) {
                IconThumb(icon: item.icon, catalog: catalog, side: 36)
                Text(item.title).font(.callout).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                if added?.item == item.id {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).padding(8)
                } else if item.needsMac && item.group == .widgets {
                    Image(systemName: "macbook").font(.caption).foregroundStyle(.secondary).padding(8)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityHint(item.needsMac ? loc("Adds it to the page. Needs the Mac.") : loc("Adds it to the page."))
        .help(item.title)
    }

    private func add(_ item: LibraryItem) {
        let result = TileLibrary.add(item, store: store, page: pageID)
        let text = result == nil ? loc("This page is full. Delete keys or choose another page.")
            : result?.grew == true ? loc("“\(item.title)” added. The page was full, so it now has more rows.") : loc("“\(item.title)” added.")
        withAnimation { added = (result == nil ? nil : item.id, text) }
        AccessibilityNotification.Announcement(text).post()
        if let result { onAdd(result.id) }
    }
}
