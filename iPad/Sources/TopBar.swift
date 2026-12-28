import PainelStore
import PainelThemes
import SwiftUI

/// Barra discreta por cima do painel, na cor de texto do tema: estado da ligação e comandos.
struct TopBar: View {
    @Bindable var session: PanelSession
    @Binding var showsInspector: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.panelTheme) private var theme
    @State private var asksToLeave = false

    var body: some View {
        HStack(spacing: 2) {
            if session.isEditing { editing } else { using }
        }
        .buttonStyle(BarButtonStyle())
        .labelStyle(.iconOnly)
        .frame(minHeight: 44)
        .padding(.horizontal, max(16, theme.spacing) - 8)
        .padding(.trailing, session.isEditing ? 8 : 0)
        .padding(.top, 4)
        // Afasta-se dos botões da janela, quando a app não ocupa o ecrã inteiro.
        .containerCornerOffset(.leading, sizeToFit: true)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder private var using: some View {
        if model.demo == nil {
            LinkChip()
        } else {
            BarLabel(symbol: "theatermasks", text: String(localized: "Demonstration: the Mac is simulated"))
            Button("Leave") { if session.store.canUndo { asksToLeave = true } else { model.leaveDemo() } }
                .labelStyle(.titleOnly).buttonStyle(BarButtonStyle(isMain: true))
                .confirmationDialog("Leave the demonstration?", isPresented: $asksToLeave, titleVisibility: .visible) {
                    Button("Leave and Lose Changes", role: .destructive) { model.leaveDemo() }
                } message: { Text("What you changed in the demonstration isn’t kept. Your own panel is untouched.") }
        }
        Spacer(minLength: 8)
        Button("Edit Panel", systemImage: "pencil") { session.isEditing = true }.keyboardShortcut("e")
        Button("Themes", systemImage: "paintpalette") { model.sheet = .themes }.keyboardShortcut("t")
        Button("Settings", systemImage: "gearshape") { model.sheet = .settings }.keyboardShortcut(",")
    }

    @ViewBuilder private var editing: some View {
        Button("Undo", systemImage: "arrow.uturn.backward") { session.store.undo() }.keyboardShortcut("z").disabled(!session.store.canUndo)
        Button("Redo", systemImage: "arrow.uturn.forward") { session.store.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!session.store.canRedo)
        Spacer(minLength: 8)
        Button("Add Key or Widget", systemImage: "plus") { model.sheet = .addTile }.keyboardShortcut("n")
        Button("Themes", systemImage: "paintpalette") { model.sheet = .themes }.keyboardShortcut("t")
        Button(session.selection == nil ? "Page Options" : "Key Options", systemImage: "slider.horizontal.3") { withAnimation { showsInspector.toggle() } }
            .accessibilityAddTraits(showsInspector ? .isSelected : [])
        Button("Done") { session.isEditing = false }.labelStyle(.titleOnly).buttonStyle(BarButtonStyle(isMain: true)).keyboardShortcut("e")
    }
}

private struct LinkChip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let summary = LinkSummary(model.link, usesMac: model.preferences.usesMac)
        Button { model.sheet = summary.fix == .pair ? .pairing : .connection } label: { BarLabel(symbol: summary.symbol, text: summary.title) }
            .accessibilityLabel("Mac: \(summary.title)")
            .accessibilityHint(summary.advice)
    }
}

private struct BarLabel: View {
    let symbol: String, text: String
    @Environment(\.panelTheme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(verbatim: text).lineLimit(1)
        }
        .font(theme.font(.subheadline))
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
        .modifier(PanelCaption())
    }
}

private struct BarButtonStyle: ButtonStyle {
    var isMain = false
    @Environment(\.panelTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Group {
            if isMain {
                configuration.label.font(theme.font(.subheadline)).foregroundStyle(theme.background)
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 16).frame(minHeight: 34)
                    .background(theme.textOnBackground, in: .capsule)
            } else {
                configuration.label.font(.title3).modifier(PanelCaption())
            }
        }
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
        .opacity(configuration.isPressed ? 0.55 : isEnabled ? 1 : 0.35)
        .hoverEffect()
    }
}
