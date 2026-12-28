import PainelEditor
import PainelPanel
import PainelStore
import PainelThemes
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var idle = IdleWatch()

    var body: some View {
        @Bindable var model = model
        PanelScreen(session: model.session, touched: idle.touched)
            .id(ObjectIdentifier(model.session))
            .overlay { if idle.isDimmed { DimCover(wake: idle.touched) } }
            // Escurece devagar, mas acorda logo, para o toque seguinte já contar.
            .animation(idle.isDimmed ? .easeInOut(duration: 1) : nil, value: idle.isDimmed)
            .background { TouchWatch(idle: idle) }
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
            .sheet(item: $model.sheet) { sheet in SheetContent(sheet: sheet).environment(model) }
            .alert("Your Panel", isPresented: storageAlert, presenting: model.panel.store.storageIssue) { _ in } message: { Text($0.localizedDescription) }
            .onChange(of: canDim, initial: true) { idle.start(after: canDim ? model.preferences.dimAfter : 0) }
            .onChange(of: model.preferences.dimAfter) { idle.start(after: canDim ? model.preferences.dimAfter : 0) }
            .onChange(of: phase == .active && model.keepsScreenOn, initial: true) { _, keepsOn in UIApplication.shared.isIdleTimerDisabled = keepsOn }
    }

    /// Nunca a meio de uma edição ou de uma folha aberta.
    private var canDim: Bool { phase == .active && model.sheet == nil && !model.session.isEditing }

    private var storageAlert: Binding<Bool> {
        let store = model.panel.store
        return Binding(get: { store.storageIssue != nil && model.sheet == nil }, set: { if !$0 { store.storageIssue = nil } })
    }
}

private struct SheetContent: View {
    let sheet: AppModel.Sheet
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let session = model.session
        Group {
            switch sheet {
            case .welcome: WelcomeView().interactiveDismissDisabled()
            case .pairing: NavigationStack { PairingView().toolbar { close } }
            case .connection: NavigationStack { ConnectionView().toolbar { close } }
            case .settings: SettingsView()
            case .themes:
                // A galeria traz a sua navegação e barra; o botão de fechar fica numa barra em baixo, sem tapar nada.
                ThemeGallery(store: session.store, target: .pad)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        Button("Done") { dismiss() }.buttonStyle(.glassProminent).controlSize(.large)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.horizontal).padding(.vertical, 10)
                            .background(.bar)
                    }
                    .presentationSizing(.page)
            case .addTile:
                AddTileView(store: session.store, pageID: session.page, catalog: session.catalog) { session.selection = $0 }
            }
        }
        .environment(session.data)
    }

    private var close: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
    }
}

/// O painel com a barra de cima e, a editar, o inspetor ao lado.
private struct PanelScreen: View {
    @Bindable var session: PanelSession
    let touched: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.horizontalSizeClass) private var width
    @State private var showsInspector = false
    @State private var isWide = true

    var body: some View {
        let deck = session.store.deck
        PanelView(store: session.store, page: $session.page, isEditing: $session.isEditing, selection: $session.selection,
                  outcomes: session.outcomes, showInspector: { showsInspector = true },
                  connectMac: model.needsFirstMac ? { model.sheet = .pairing } : nil,
                  // O VoiceOver e o teclado acionam teclas sem tocar no ecrã.
                  perform: { touched(); session.perform($0.id, $1) })
            .safeAreaInset(edge: .top, spacing: 0) { TopBar(session: session, showsInspector: $showsInspector) }
            .environment(\.panelTheme, resolveTheme(deck.appearance.pad, custom: deck.customThemes, scheme: scheme, increasedContrast: contrast == .increased))
            .environment(session.data)
            // O teclado do ecrã fica por cima do painel, sem o apertar; o inspetor continua a afastar-se dele.
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .inspector(isPresented: $showsInspector) { inspector }
            .onChange(of: session.isEditing) { _, isEditing in
                // Ao alto ou numa janela estreita o inspetor deixaria teclas minúsculas: só abre a pedido.
                withAnimation { showsInspector = isEditing && (showsInspector || (width == .regular && isWide)) }
                if isEditing, session.data.isConnected { session.catalog.refresh() }
            }
            .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
            .onChange(of: width) { if width == .compact { showsInspector = false } }
    }

    private var inspector: some View {
        NavigationStack {
            Group {
                if let tile = session.selection, session.store.deck.tiles.contains(where: { $0.id == tile }) {
                    TileInspector(store: session.store, tileID: tile, catalog: session.catalog)
                } else {
                    PageInspector(store: session.store, pageID: session.page, catalog: session.catalog) { session.page = $0 }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if width == .compact { ToolbarItem(placement: .confirmationAction) { Button("Done") { showsInspector = false } } }
            }
        }
        .environment(session.data)
        .inspectorColumnWidth(min: 290, ideal: 320, max: 400)
        .presentationDetents([.medium, .large])
        // Numa janela estreita, o painel continua a responder por trás da folha.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}
