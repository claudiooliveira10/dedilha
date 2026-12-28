import PainelModel
import PainelStore
import PainelThemes
import SwiftUI

/// Galeria dos temas, com ajustes e temas próprios. Traz a sua navegação: apresentar numa folha, num separador ou numa janela.
public struct ThemeGallery: View {
    let store: DeckStore
    @State private var target: ThemeTarget
    @State private var path: [Destination] = []

    enum Destination: Hashable { case adjust(ThemeTarget), edit(UUID) }

    public init(store: DeckStore, target: ThemeTarget) {
        self.store = store
        _target = State(initialValue: target)
    }

    public var body: some View {
        NavigationStack(path: $path) {
            GalleryPage(store: store, target: $target, open: { path.append($0) })
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case .adjust(let target): ThemeAdjustments(store: store, target: target)
                    case .edit(let id): ThemeEditor(store: store, id: id, target: target)
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 620, minHeight: 480)
        #endif
    }
}

/// Filtro da galeria.
struct ThemeFilter: Equatable {
    var search = ""
    var character: ThemeCharacter?

    func matches(_ theme: Theme, family: ThemeFamily? = nil) -> Bool {
        if let character, theme.character != character { return false }
        let search = search.trimmingCharacters(in: .whitespaces)
        return search.isEmpty || theme.displayName.localizedStandardContains(search) || family?.title.localizedStandardContains(search) == true
    }
}

private struct GalleryPage: View {
    let store: DeckStore
    @Binding var target: ThemeTarget
    let open: (ThemeGallery.Destination) -> Void

    @State private var filter = ThemeFilter()
    @State private var importsFile = false
    @State private var problem: String?
    @State private var doomed: CustomTheme?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var appearance: PainelModel.Appearance { store.deck.appearance }
    private var selection: ThemeSelection { appearance[target] }
    private var shown: ResolvedTheme { resolveTheme(selection, custom: store.deck.customThemes, scheme: scheme, increasedContrast: contrast == .increased) }

    @State private var width: CGFloat = 800
    /// Cada família tem seis temas: 6, 3 ou 2 por linha nunca deixam uma linha a meio.
    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 16), count: width > 1_080 ? 6 : width > 540 ? 3 : 2) }

    var body: some View {
        let families = ThemeCatalog.shared.families.map { family in (family, ThemeCatalog.shared.themes(in: family).filter { filter.matches($0, family: family) }) }.filter { !$0.1.isEmpty }
        let own = store.deck.customThemes.filter { filter.matches($0.theme) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if filter == ThemeFilter() { current }
                Picker(loc("Show"), selection: $filter.character) {
                    Text(loc("All")).tag(ThemeCharacter?.none)
                    Text(loc("Light")).tag(ThemeCharacter?.some(.claro))
                    Text(loc("Dark")).tag(ThemeCharacter?.some(.escuro))
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 360, alignment: .leading)
                if !own.isEmpty {
                    family(loc("My Themes"), loc("Themes you created or received")) {
                        ForEach(own) { custom in
                            card(custom.theme, id: custom.id.uuidString) {
                                Button(loc("Edit"), systemImage: "slider.horizontal.3") { open(.edit(custom.id)) }
                                Button(loc("Duplicate"), systemImage: "plus.square.on.square") { duplicate(custom.theme) }
                                ShareLink(item: ThemeFile(theme: custom.theme), preview: SharePreview(custom.theme.name)) { Label(loc("Share…"), systemImage: "square.and.arrow.up") }
                                Button(loc("Delete"), systemImage: "trash", role: .destructive) { doomed = custom }
                            }
                        }
                    }
                }
                ForEach(families, id: \.0) { item in
                    family(item.0.title, item.0.idea) {
                        ForEach(item.1) { theme in
                            card(theme, id: theme.id) { Button(loc("Duplicate and Edit"), systemImage: "plus.square.on.square") { duplicate(theme) } }
                        }
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
            .padding()
            .frame(maxWidth: 1_200)
            .frame(maxWidth: .infinity)
        }
        .overlay { if families.isEmpty && own.isEmpty { ContentUnavailableView.search(text: filter.search) } }
        .searchable(text: $filter.search, prompt: loc("Search themes"))
        .navigationTitle(loc("Themes"))
        .toolbar {
            ToolbarItem {
                Menu(loc("More"), systemImage: "ellipsis") {
                    Button(loc("New Theme from This One"), systemImage: "plus") { duplicate(shown.source(in: store)) }
                    Button(loc("Open Theme File…"), systemImage: "square.and.arrow.down") { importsFile = true }
                }
            }
        }
        .fileImporter(isPresented: $importsFile, allowedContentTypes: [.json]) { receive($0) }
        .alert(loc("Theme Not Opened"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
        .confirmationDialog(loc("Delete “\(doomed?.theme.name ?? "")”?"), isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }), titleVisibility: .visible, presenting: doomed) { theme in
            Button(loc("Delete Theme"), role: .destructive) { store.deleteTheme(theme.id) }
        } message: { _ in Text(loc("Where it is in use, the original theme returns. You can undo this.")) }
    }

    // MARK: Tema atual

    private var current: some View {
        VStack(alignment: .leading, spacing: 16) {
            devices
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) { preview.frame(width: 400); details.frame(minWidth: 260, maxWidth: .infinity, alignment: .leading) }
                VStack(alignment: .leading, spacing: 16) { preview.frame(maxWidth: 480); details }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 22))
    }

    @ViewBuilder private var devices: some View {
        Toggle(loc("Same theme on iPad and Mac"), isOn: Binding(get: { appearance.linked }, set: { linked in
            var new = appearance
            let selection = new[target]
            new.linked = linked
            if linked { new[target] = selection } else { new.mac = new.pad }
            store.setAppearance(new)
        }))
        .frame(maxWidth: 400, alignment: .leading)
        if !appearance.linked {
            Picker(loc("Device"), selection: $target) { ForEach(ThemeTarget.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 260, alignment: .leading)
        }
    }

    private var preview: some View { ThemePreview(theme: shown).clipShape(.rect(cornerRadius: 16)) }

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(shown.theme.displayName).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Toggle(loc("Follow light and dark"), isOn: change(\.followsSystem)).frame(maxWidth: 400, alignment: .leading)
            if selection.followsSystem { Text(pairing).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button(loc("Adjust…"), systemImage: "slider.horizontal.3") { open(.adjust(target)) }
                if let id = UUID(uuidString: shown.theme.id), store.deck.customThemes.contains(where: { $0.id == id }) {
                    Button(loc("Edit"), systemImage: "paintbrush") { open(.edit(id)) }
                } else {
                    Button(loc("Duplicate and Edit"), systemImage: "plus.square.on.square") { duplicate(shown.source(in: store)) }
                }
            }
            .buttonStyle(.bordered)
        }
    }

    /// Diz que tema aparece de dia e de noite, para a escolha de um tema claro com o sistema escuro não parecer um erro.
    private var pairing: String {
        let names = [ColorScheme.light, .dark].map { resolveTheme(selection, custom: store.deck.customThemes, scheme: $0, increasedContrast: false).theme.displayName }
        return names[0] == names[1] ? loc("This theme has no counterpart, so it stays the same.") : loc("Light: \(names[0]). Dark: \(names[1]).")
    }

    private func change<Value>(_ part: WritableKeyPath<ThemeSelection, Value>) -> Binding<Value> {
        Binding(get: { selection[keyPath: part] }, set: { value in
            var new = appearance
            new[target][keyPath: part] = value
            store.setAppearance(new)
        })
    }

    // MARK: Lista

    private func family(_ title: String, _ idea: String, @ViewBuilder cards: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(idea).font(.subheadline).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: columns, spacing: 18) { cards() }
        }
    }

    private func card(_ theme: Theme, id: String, @ViewBuilder menu: @escaping () -> some View) -> some View {
        let isSelected = selection.themeID == id
        return VStack(alignment: .leading, spacing: 8) {
            Button { choose(theme, id: id) } label: { Color.clear.aspectRatio(ThemePreview.base.width / ThemePreview.base.height, contentMode: .fit).contentShape(.rect) }
                .buttonStyle(.plain)
                .background { ThemePreview(theme: theme.resolved(increasedContrast: contrast == .increased)) }
                .clipShape(.rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isSelected ? 4 : 1).allowsHitTesting(false) }
                .contextMenu { menu() }
                .accessibilityLabel(theme.displayName)
                .accessibilityValue(theme.character == .claro ? loc("Light") : loc("Dark"))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            HStack(spacing: 6) {
                if isSelected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                Text(theme.displayName).font(.callout).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: theme.character == .claro ? "sun.max" : "moon").font(.caption).foregroundStyle(.secondary)
                Menu { menu() } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect) }
                    .menuIndicator(.hidden)
                    .buttonStyle(.plain)
                    .accessibilityLabel(loc("Options for \(theme.displayName)"))
                    // A área de toque cresce para fora, sem afastar o resto.
                    .padding(-8)
            }
        }
    }

    private func choose(_ theme: Theme, id: String) {
        var new = appearance
        new[target].choose(theme, id: id, in: scheme)
        store.setAppearance(new)
    }

    /// Ao duplicar o tema em uso, a cópia passa a estar em uso: o que se altera a seguir vê-se logo no painel.
    private func duplicate(_ theme: Theme) {
        let copy = theme.copy(named: loc("\(theme.displayName) Copy"), stamp: appearance.stamp)
        store.upsert(copy)
        if [selection.themeID, shown.theme.id].contains(theme.id) { choose(copy.theme, id: copy.id.uuidString) }
        open(.edit(copy.id))
    }

    private func receive(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get(), scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let theme = try ThemeFile.decode(Data(contentsOf: url))
            store.upsert(theme.copy(named: theme.name, stamp: appearance.stamp))
        } catch { problem = error.localizedDescription }
    }
}

private extension ResolvedTheme {
    /// O tema de origem, sem os ajustes do utilizador.
    @MainActor func source(in store: DeckStore) -> Theme {
        ThemeCatalog.shared.theme(id: theme.id) ?? store.deck.customThemes.first { $0.id.uuidString == theme.id }?.theme ?? theme
    }
}
