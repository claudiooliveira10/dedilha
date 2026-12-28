import PainelModel
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Escolha do ícone: símbolo, emoji, ícone de app do Mac ou imagem própria.
struct IconPicker: View {
    let catalog: MacCatalog
    @Binding var icon: TileIcon

    private enum Source: String, CaseIterable, Identifiable {
        case symbols, emoji, apps, image
        var id: Self { self }
        var title: String {
            switch self {
            case .symbols: loc("Symbols")
            case .emoji: loc("Emoji")
            case .apps: loc("Apps")
            case .image: loc("Image")
            }
        }
    }

    @State private var source = Source.symbols
    @State private var search = ""

    var body: some View {
        SheetFrame(title: loc("Icon"), search: $search) {
            VStack(spacing: 0) {
                Picker(loc("Kind of icon"), selection: $source) {
                    ForEach(catalog.storeImage == nil ? Source.allCases.filter { $0 != .image } : Source.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding([.horizontal, .bottom])
                .padding(.top, 8)
                switch source {
                case .symbols: SymbolGrid(icon: $icon, search: $search)
                case .emoji: EmojiGrid(icon: $icon)
                case .apps: AppIconGrid(catalog: catalog, icon: $icon, search: $search)
                case .image: ImageSource(catalog: catalog, icon: $icon)
                }
            }
        }
        .onAppear {
            source = switch icon {
            case .symbol: .symbols
            case .emoji: .emoji
            case .app: .apps
            case .image: catalog.storeImage == nil ? .symbols : .image
            }
        }
    }
}

/// Célula de uma grelha de ícones, com realce da escolhida.
private struct IconCell<Content: View>: View {
    let name: String
    let isSelected: Bool
    let choose: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: choose) {
            content
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(isSelected ? AnyShapeStyle(.tint.opacity(0.22)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
                .overlay { if isSelected { RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 2) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(name)
    }
}

private let iconColumns = [GridItem(.adaptive(minimum: 48, maximum: 72), spacing: 6)]

private struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8).accessibilityAddTraits(.isHeader)
    }
}

private struct SymbolGrid: View {
    @Binding var icon: TileIcon
    @Binding var search: String

    var body: some View {
        let found = SymbolLibrary.shared.search(search)
        ScrollView {
            LazyVGrid(columns: iconColumns, spacing: 6) {
                ForEach(found) { category in
                    Section {
                        ForEach(category.symbols, id: \.self) { name in
                            IconCell(name: SymbolLibrary.shared.name(of: name), isSelected: icon == .symbol(name), choose: { icon = .symbol(name) }) {
                                Image(systemName: name).font(.system(size: 22))
                            }
                        }
                    } header: { SectionTitle(text: category.title) }
                }
            }
            .padding([.horizontal, .bottom])
        }
        .overlay { if found.isEmpty { ContentUnavailableView.search(text: search) } }
        .searchable(text: $search, prompt: loc("Search symbols"))
    }
}

private struct EmojiGrid: View {
    @Binding var icon: TileIcon
    @State private var typed = ""

    var body: some View {
        VStack(spacing: 8) {
            TextField(loc("Type or paste any emoji"), text: $typed)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)
                .onChange(of: typed) {
                    guard !typed.isEmpty else { return }
                    if let emoji = EmojiLibrary.emoji(in: typed) { icon = .emoji(emoji) }
                    typed = ""
                }
            ScrollView {
                LazyVGrid(columns: iconColumns, spacing: 6) {
                    ForEach(EmojiLibrary.groups, id: \.id) { group in
                        Section {
                            ForEach(group.emoji, id: \.self) { emoji in
                                IconCell(name: emoji, isSelected: icon == .emoji(emoji), choose: { icon = .emoji(emoji) }) {
                                    Text(verbatim: emoji).font(.system(size: 28))
                                }
                            }
                        } header: { SectionTitle(text: EmojiLibrary.title(group.id)) }
                    }
                }
                .padding([.horizontal, .bottom])
            }
        }
    }
}

private struct AppIconGrid: View {
    let catalog: MacCatalog
    @Binding var icon: TileIcon
    @Binding var search: String

    private var found: [MacApp] { search.isEmpty ? catalog.apps : catalog.apps.filter { $0.name.localizedStandardContains(search) } }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 110), spacing: 8)], spacing: 8) {
                ForEach(found) { app in
                    let own = TileIcon.app(bundleID: app.bundleID)
                    IconCell(name: app.name, isSelected: icon == own, choose: { icon = own }) {
                        VStack(spacing: 4) {
                            IconThumb(icon: own, catalog: catalog, side: 44)
                            Text(app.name).font(.caption).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
                        }
                        .padding(6)
                    }
                }
            }
            .padding([.horizontal, .bottom])
        }
        .overlay {
            if catalog.apps.isEmpty { MissingFromMac(catalog: catalog, what: .apps) } else if found.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .searchable(text: $search, prompt: loc("Search apps"))
        .task { if catalog.apps.isEmpty { catalog.refresh() } }
    }
}

private struct ImageSource: View {
    let catalog: MacCatalog
    @Binding var icon: TileIcon

    var body: some View {
        VStack(spacing: 20) {
            if case .image = icon {
                IconThumb(icon: icon, catalog: catalog, side: 140)
            } else {
                Image(systemName: "photo.badge.plus").font(.system(size: 64)).foregroundStyle(.secondary).frame(height: 140).accessibilityHidden(true)
            }
            ImageImporter(catalog: catalog, limit: 1) { ids in if let id = ids.last { icon = .image(assetID: id) } }
            Text(loc("The image is made smaller, and the place where it was taken is removed.")).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: 420, maxHeight: .infinity, alignment: .top)
    }
}

/// Botões para trazer imagens das Fotografias ou de ficheiros. O sistema só entrega à app as que forem escolhidas.
struct ImageImporter: View {
    let catalog: MacCatalog
    let limit: Int
    let add: ([String]) -> Void

    @State private var picked: [PhotosPickerItem] = []
    @State private var choosesFile = false
    @State private var isLoading = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PhotosPicker(selection: $picked, maxSelectionCount: limit, matching: .images) { Label(loc("Photos…"), systemImage: "photo.on.rectangle") }
                Button(loc("Files…"), systemImage: "folder") { choosesFile = true }
                if isLoading { ProgressView().controlSize(.small) }
            }
            .buttonStyle(.bordered)
            .disabled(isLoading)
            if let problem { Notice(text: problem) }
        }
        .onChange(of: picked) { if !picked.isEmpty { load(picked) } }
        .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.image], allowsMultipleSelection: limit > 1) { result in
            switch result {
            case .success(let urls): store(urls.prefix(limit).map { url in { try Self.read(url) } })
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }

    private func load(_ items: [PhotosPickerItem]) {
        isLoading = true
        Task {
            var found: [Data] = [], failure: String?
            for item in items {
                do {
                    if let data = try await item.loadTransferable(type: Data.self) { found.append(data) } else { failure = loc("One of the photos could not be read.") }
                } catch { failure = error.localizedDescription }
            }
            picked = []
            isLoading = false
            store(found.map { data in { data } })
            if let failure { problem = failure }
        }
    }

    private func store(_ sources: [() throws -> Data]) {
        guard let storeImage = catalog.storeImage else { return }
        problem = nil
        var ids: [String] = []
        for source in sources {
            do { ids.append(try storeImage(try source())) } catch { problem = error.localizedDescription }
        }
        if !ids.isEmpty { add(ids) }
    }

    private static func read(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }
}
