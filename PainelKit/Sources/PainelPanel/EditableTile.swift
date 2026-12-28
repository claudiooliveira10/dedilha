import PainelModel
import PainelThemes
import PainelWidgets
import SwiftUI

/// Arrasto em curso. Só existe um de cada vez: outros dedos não o alteram.
struct TileDrag: Equatable {
    enum Handle: Hashable { case body, start, end }
    let id: UUID, handle: Handle
    var translation = CGSize.zero
    var target: GridFrame
    /// Lugar das peças desviadas; `nil` = não há espaço e largar não muda nada.
    var displaced: [UUID: GridFrame]? = [:]
}

/// Tudo o que se pode fazer a uma peça sem a arrastar: por menu, teclado ou VoiceOver.
enum TileCommand: Hashable {
    case change(TileChange), duplicate, delete, moveTo(page: UUID), open(page: UUID)
}

/// Peça em modo de edição: tocar escolhe, arrastar move, os cantos redimensionam.
struct EditableTile<Content: View>: View {
    static var space: NamedCoordinateSpace { .named("painel") }

    let tile: Tile
    let isSelected: Bool
    let isDragged: Bool
    let otherPages: [Page]
    let select: () -> Void
    let drag: (TileDrag.Handle, CGSize) -> Void
    let drop: () -> Void
    let cancel: (TileDrag.Handle) -> Void
    let command: (TileCommand) -> Void
    @ViewBuilder let content: Content
    @Environment(\.panelTheme) private var theme

    var body: some View {
        content
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .overlay { if isSelected { outline } }
            .contentShape(.rect)
            .onTapGesture(perform: select)
            .modifier(dragging(.body))
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat], action: arrow)
            .onKeyPress(keys: [.delete, .deleteForward]) { _ in isSelected ? command(.delete) : select(); return .handled }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tile.spokenTitle)
            .accessibilityValue(text("Column \(tile.frame.column + 1), row \(tile.frame.row + 1), \(tile.frame.width) by \(tile.frame.height)"))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, select)
            .accessibilityActions {
                commands
                ForEach(otherPages) { page in Button(text("Move to \(page.name)")) { command(.moveTo(page: page.id)) } }
                deletion
            }
            .overlay(alignment: .topLeading) { if !isDragged { badge.offset(x: -14, y: -14) } }
            .overlay(alignment: .bottomLeading) { if isSelected { handle(.start).offset(x: -22, y: 22) } }
            .overlay(alignment: .bottomTrailing) { if isSelected { handle(.end).offset(x: 22, y: 22) } }
            .overlay(alignment: .topTrailing) { if isSelected, !isDragged { menu.offset(x: 22, y: -22) } }
    }

    private var outline: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).stroke(theme.background, lineWidth: 6)
            RoundedRectangle(cornerRadius: 10).stroke(theme.textOnBackground, lineWidth: 3)
        }
    }

    private func handle(_ handle: TileDrag.Handle) -> some View {
        knob(handle == .start ? "arrow.up.right.and.arrow.down.left" : "arrow.up.left.and.arrow.down.right").modifier(dragging(handle)).accessibilityHidden(true)
    }

    /// Escondido do VoiceOver, que já tem "Apagar" nas ações da peça.
    private var badge: some View {
        Button { command(.delete) } label: { knob("minus", on: .red, ink: .white) }
            .buttonStyle(.plain)
            .help(text("Delete"))
            .accessibilityHidden(true)
    }

    private var menu: some View {
        Menu {
            Section { deletion }
            commands
            if !otherPages.isEmpty {
                Menu(text("Move to Page"), systemImage: "rectangle.portrait.and.arrow.right") {
                    ForEach(otherPages) { page in Button(page.name) { command(.moveTo(page: page.id)) } }
                }
            }
        } label: { knob("ellipsis") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .accessibilityHidden(true)
    }

    private func knob(_ symbol: String, on fill: Color? = nil, ink: Color? = nil) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(ink ?? theme.background)
            .frame(width: 26, height: 26)
            .background(fill ?? theme.textOnBackground, in: .circle)
            .overlay { Circle().stroke(theme.background, lineWidth: 2) }
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }

    private func dragging(_ handle: TileDrag.Handle) -> DragReporting {
        DragReporting(space: Self.space, changed: { drag(handle, $0) }, ended: drop, cancelled: { cancel(handle) })
    }

    private func arrow(_ press: KeyPress) -> KeyPress.Result {
        // A peça em foco pode ainda não estar escolhida: a primeira tecla mostra qual é, em vez de a mudar às cegas.
        guard isSelected else { select(); return .handled }
        let (x, y) = switch press.key { case .leftArrow: (-1, 0); case .rightArrow: (1, 0); case .upArrow: (0, -1); default: (0, 1) }
        command(.change(press.modifiers.contains(.shift) ? .resize(columns: x, rows: y) : .move(columns: x, rows: y)))
        return .handled
    }

    @ViewBuilder private var commands: some View {
        if case .key(let key) = tile.content, case .openPage(let page) = key.action {
            Button(text("Open Page"), systemImage: "arrow.forward.square") { command(.open(page: page)) }
        }
        Section(text("Move")) {
            change("Move Left", "arrow.left", .move(columns: -1, rows: 0))
            change("Move Right", "arrow.right", .move(columns: 1, rows: 0))
            change("Move Up", "arrow.up", .move(columns: 0, rows: -1))
            change("Move Down", "arrow.down", .move(columns: 0, rows: 1))
        }
        Section(text("Size")) {
            change("Wider", "arrow.left.and.right", .resize(columns: 1, rows: 0))
            change("Narrower", "arrow.right.and.line.vertical.and.arrow.left", .resize(columns: -1, rows: 0))
            change("Taller", "arrow.up.and.down", .resize(columns: 0, rows: 1))
            change("Shorter", "arrow.down.and.line.horizontal.and.arrow.up", .resize(columns: 0, rows: -1))
        }
        Button(text("Duplicate"), systemImage: "plus.square.on.square") { command(.duplicate) }
    }

    private var deletion: some View {
        Button(text("Delete"), systemImage: "trash", role: .destructive) { command(.delete) }
    }

    private func change(_ title: String.LocalizationValue, _ symbol: String, _ change: TileChange) -> some View {
        Button(text(title), systemImage: symbol) { command(.change(change)) }
    }
}

/// Arrasto que também avisa quando o sistema o interrompe (outra app, notificação), para nada ficar a meio.
private struct DragReporting: ViewModifier {
    let space: NamedCoordinateSpace
    let changed: (CGSize) -> Void
    let ended: () -> Void
    let cancelled: () -> Void
    @GestureState private var isActive = false

    func body(content: Content) -> some View {
        content
            .highPriorityGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: space)
                    .updating($isActive) { _, active, _ in active = true }
                    .onChanged { changed($0.translation) }
                    .onEnded { _ in ended() })
            .onChange(of: isActive) {
                // Num fim normal, `ended` já tratou do arrasto e isto não faz nada.
                if !isActive { Task { cancelled() } }
            }
    }
}

extension Tile {
    var spokenTitle: String {
        switch content {
        case .key(let key): key.spokenTitle
        case .widget(let widget): String(localized: widget.kind.title)
        }
    }
}
