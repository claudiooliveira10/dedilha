import PainelModel
import PainelStore
import SwiftUI

/// Edição de uma página. Tal como `TileInspector`, é um `Form` sem navegação própria.
public struct PageInspector: View {
    let store: DeckStore
    let pageID: UUID
    let catalog: MacCatalog
    let onAddPage: (UUID) -> Void

    private enum Sheet: Identifiable {
        case icon, apps
        var id: Self { self }
    }

    @State private var sheet: Sheet?
    @State private var confirmsDeletion = false

    /// `onAddPage` recebe o id de uma página principal acabada de criar, para a mostrar.
    public init(store: DeckStore, pageID: UUID, catalog: MacCatalog, onAddPage: @escaping (UUID) -> Void = { _ in }) {
        self.store = store; self.pageID = pageID; self.catalog = catalog; self.onAddPage = onAddPage
    }

    public var body: some View {
        if let page = store.deck.pages.first(where: { $0.id == pageID }) {
            form(page, Binding(get: { page }, set: { store.upsert($0) }))
        } else {
            ContentUnavailableView(loc("This page no longer exists."), systemImage: "rectangle.dashed")
        }
    }

    private func form(_ page: Page, _ binding: Binding<Page>) -> some View {
        Form {
            Section(loc("Page")) {
                NameField(title: loc("Name"), text: binding.name)
                ChoiceRow(title: loc("Icon"), spokenValue: page.icon.spokenName(catalog), action: { sheet = .icon }) { IconThumb(icon: page.icon, catalog: catalog, side: 24) }
                Picker(loc("Inside"), selection: binding.parentID) {
                    Text(loc("Main Pages")).tag(UUID?.none)
                    ForEach(possibleParents, id: \.page.id) { item in
                        Text(verbatim: String(repeating: "\u{2003}", count: item.depth) + item.page.name).tag(UUID?.some(item.page.id))
                    }
                }
            }
            Section {
                Stepper(value: binding.columns, in: 1...12) { LabeledContent(loc("Columns"), value: page.columns.formatted()) }
                Stepper(value: binding.rows, in: 1...100) { LabeledContent(loc("Rows"), value: page.rows.formatted()) }
            } header: { Text(loc("Grid")) } footer: {
                Text(loc("If the grid gets smaller, the keys move to fit. Rows with keys are kept."))
            }
            Section {
                ForEach(page.autoShowBundleIDs, id: \.self) { id in
                    HStack {
                        IconThumb(icon: .app(bundleID: id), catalog: catalog, side: 24)
                        Text(catalog.apps.first { $0.bundleID == id }?.name ?? id)
                        Spacer()
                        Button(loc("Remove"), systemImage: "minus.circle.fill") { binding.wrappedValue.autoShowBundleIDs.removeAll { $0 == id } }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                    }
                }
                Button(loc("Choose Apps…")) { sheet = .apps }
            } header: { Text(loc("Show Automatically")) } footer: {
                Text(loc("This page appears when one of these apps is in front on the Mac."))
            }
            Section {
                let row = store.siblings(of: page), index = row.firstIndex { $0.id == page.id } ?? 0
                Button(loc("New Page"), systemImage: "plus") {
                    let new = store.addPage(named: loc("New Page"))
                    if store.deck.pages.contains(where: { $0.id == new }) { onAddPage(new) }
                }
                Button(loc("Move Earlier"), systemImage: "arrow.left") { store.movePage(page, by: -1) }.disabled(index == 0)
                Button(loc("Move Later"), systemImage: "arrow.right") { store.movePage(page, by: 1) }.disabled(index >= row.count - 1)
                Button(loc("Delete Page"), systemImage: "trash", role: .destructive) { confirmsDeletion = true }.tint(.red).disabled(doomed.count == store.deck.pages.count)
            } footer: {
                if doomed.count == store.deck.pages.count { Text(loc("The last page cannot be deleted.")) }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .icon: IconPicker(catalog: catalog, icon: binding.icon)
            case .apps: AppSetPicker(catalog: catalog, selection: binding.autoShowBundleIDs)
            }
        }
        .confirmationDialog(loc("Delete “\(page.name)”?"), isPresented: $confirmsDeletion, titleVisibility: .visible) {
            Button(loc("Delete Page"), role: .destructive) { store.deletePage(pageID) }
        } message: { Text(deletionMessage) }
    }

    /// A página e as que tem dentro.
    private var doomed: Set<UUID> { Set(store.orderedPages(under: pageID).map(\.page.id) + [pageID]) }

    private var possibleParents: [(page: Page, depth: Int)] {
        let own = doomed
        return store.orderedPages().filter { !own.contains($0.page.id) }
    }

    private var deletionMessage: String {
        let own = doomed
        return Self.deletionMessage(pages: own.count, items: store.deck.tiles.count { own.contains($0.pageID) })
    }

    static func deletionMessage(pages: Int, items: Int) -> String {
        if items == 0 { return pages == 1 ? loc("You can undo this.") : loc("The pages inside it are deleted too. You can undo this.") }
        return pages == 1 ? loc("Its \(items) keys and widgets are deleted too. You can undo this.")
            : loc("The pages inside it are deleted too, with \(items) keys and widgets in all. You can undo this.")
    }
}
