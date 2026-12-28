import PainelModel
import PainelPanel
import PainelStore
import PainelThemes
import SwiftUI

/// O painel com o tema deste Mac, igual na janela e na barra de menus.
struct ThemedPanel: View {
    let model: AppModel
    @Bindable var session: PanelSession
    /// Fora da janela, editar abre a janela.
    var opensEditor = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        PanelView(store: model.store, page: $session.page, isEditing: isEditing, selection: $session.selection,
                  outcomes: session.outcomes) { session.perform($0, $1, on: model.mac) }
            .environment(model.widgets)
            .environment(\.panelTheme, resolveTheme(model.themeSelection, custom: model.store.deck.customThemes, scheme: scheme, increasedContrast: contrast == .increased))
            .overlay(alignment: .top) {
                if let problem = model.widgetProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: .rect(cornerRadius: 14))
                        .padding(12)
                        .transition(.opacity)
                        .onAppear { AccessibilityNotification.Announcement(problem).post() }
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.widgetProblem)
    }

    private var isEditing: Binding<Bool> {
        opensEditor ? Binding(get: { false }, set: { if $0 { model.edit(page: session.page) } }) : $session.isEditing
    }
}
