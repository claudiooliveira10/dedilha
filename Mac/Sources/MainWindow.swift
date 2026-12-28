import AppKit
import PainelEditor
import PainelStore
import SwiftUI

/// O painel em janela, com a mesma edição que há no iPad.
struct MainWindow: View {
    let model: AppModel
    @Bindable private var session: PanelSession
    @State private var addsTile = false

    init(model: AppModel) {
        self.model = model
        session = model.window
    }

    var body: some View {
        ThemedPanel(model: model, session: session)
            .frame(minWidth: 520, minHeight: 380)
            .inspector(isPresented: $session.isEditing) {
                inspector.inspectorColumnWidth(min: 280, ideal: 320, max: 420)
            }
            .environment(model.widgets)
            .toolbar { tools }
            .withoutTitleBar()
            .sheet(isPresented: $addsTile) {
                AddTileView(store: model.store, pageID: session.page, catalog: model.catalog) { session.selection = $0 }
                    .environment(model.widgets)
                    .frame(width: 620, height: 520)
            }
            .alert("Your Panel", isPresented: Binding(get: { model.store.storageIssue != nil }, set: { if !$0 { model.store.storageIssue = nil } })) {} message: {
                Text(model.store.storageIssue?.errorDescription ?? "")
            }
    }

    @ViewBuilder private var inspector: some View {
        if let tile = session.selection {
            TileInspector(store: model.store, tileID: tile, catalog: model.catalog)
        } else {
            PageInspector(store: model.store, pageID: session.page, catalog: model.catalog) { session.page = $0 }
        }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        // Sem título, os botões iam para a esquerda.
        if #available(macOS 26, *) { ToolbarSpacer(.flexible) }
        if session.isEditing {
            ToolbarItemGroup {
                Button("Undo", systemImage: "arrow.uturn.backward") { model.store.undo() }.disabled(!model.store.canUndo).help("Undo")
                Button("Redo", systemImage: "arrow.uturn.forward") { model.store.redo() }.disabled(!model.store.canRedo).help("Redo")
            }
            ToolbarItem {
                Menu("Add", systemImage: "plus") {
                    Button("Key or Widget…", systemImage: "square.badge.plus") { addsTile = true }
                    Button("New Page", systemImage: "rectangle.badge.plus") { model.addPage() }
                }
                .help("Add a key, a widget or a page")
            }
        }
        ToolbarItem {
            Button("Themes", systemImage: "paintpalette") { model.show(.themes) }.help("Choose a theme")
        }
        if !model.isPadConnected {
            ToolbarItem {
                Button("Pair iPad", systemImage: "ipad.landscape") { model.show(.pairing) }.help("Pair an iPad with this Mac")
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            if session.isEditing {
                Button("Done") { session.isEditing = false }
            } else {
                Button("Edit", systemImage: "slider.horizontal.3") { session.isEditing = true }.help("Edit the panel")
            }
        }
    }
}

struct PanelCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Page") { model.addPage() }.keyboardShortcut("n")
        }
        CommandGroup(replacing: .importExport) {
            Button("Import Panel…") { Task { await Dialog.importPanel(model.store) } }
            Button("Export Panel…") { Task { await Dialog.exportPanel(model.store) } }
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { undo("undo:", if: \.canUndo) { model.store.undo() } }.keyboardShortcut("z")
            Button("Redo") { undo("redo:", if: \.canRedo) { model.store.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandMenu("Panel") {
            Button(model.window.isEditing ? "Finish Editing" : "Edit Panel") {
                if model.window.isEditing { model.window.isEditing = false } else { model.edit(page: model.window.page) }
            }
            .keyboardShortcut("e")
            Button("Themes…") { model.show(.themes) }.keyboardShortcut("t")
            Divider()
            Button("Pair iPad…") { model.show(.pairing) }
        }
        CommandGroup(replacing: .help) {
            Button("Welcome Guide") { model.show(.welcome) }
        }
    }

    /// A escrever num campo de texto, anula primeiro a escrita; sem escrita por anular, anula a edição do painel.
    private func undo(_ textAction: String, if isPossible: KeyPath<UndoManager, Bool>, panel: () -> Void) {
        let text = NSApp.keyWindow?.firstResponder as? NSText
        if text?.undoManager?[keyPath: isPossible] == true { NSApp.sendAction(Selector(textAction), to: nil, from: nil) } else { panel() }
    }
}

private extension View {
    @ViewBuilder func withoutTitleBar() -> some View {
        if #available(macOS 15, *) {
            toolbar(removing: .title).toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            toolbarBackground(.hidden, for: .windowToolbar)
        }
    }
}
