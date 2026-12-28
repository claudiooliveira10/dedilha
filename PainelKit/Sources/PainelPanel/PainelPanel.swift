import PainelModel
import PainelStore
import PainelThemes
import PainelWidgets
import SwiftUI

/// O painel: fundo do tema, teclas e widgets da página, e as páginas em baixo.
///
/// Precisa de `panelTheme` e de `WidgetData` no ambiente. Mudar de página é resolvido aqui; `perform`
/// só recebe ações para o Mac. Em cada toque, a app deve primeiro retirar de `outcomes` o resultado anterior dessa
/// tecla: um resultado igual ao que já lá está não é novidade e não volta a aparecer.
public struct PanelView: View {
    let store: DeckStore
    @Binding var pageID: UUID
    @Binding var isEditing: Bool
    @Binding var selection: UUID?
    let outcomes: [UUID: ActionOutcome]
    let perform: (Tile, DeckAction) -> Void
    let showInspector: () -> Void
    let connectMac: (() -> Void)?

    @Environment(WidgetData.self) private var data: WidgetData
    @Environment(\.panelTheme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var feedback = PanelFeedback()
    /// Páginas percorridas; a última é a atual.
    @State private var trail: [UUID] = []
    @State private var drag: TileDrag?
    @State private var swipe = Swipe()
    @State private var pendingSteps: (tile: UUID, task: Task<Void, Never>)?
    @FocusState private var focus: UUID?

    /// `showInspector` abre o inspetor da peça escolhida, se a app não o mostrar sempre a editar.
    /// `connectMac` só se passa quando ainda não há nenhum Mac emparelhado: muda o aviso e oferece a ligação.
    public init(store: DeckStore, page: Binding<UUID>, isEditing: Binding<Bool>, selection: Binding<UUID?>,
                outcomes: [UUID: ActionOutcome], showInspector: @escaping () -> Void = {}, connectMac: (() -> Void)? = nil,
                perform: @escaping (Tile, DeckAction) -> Void) {
        self.store = store
        _pageID = page
        _isEditing = isEditing
        _selection = selection
        self.outcomes = outcomes
        self.perform = perform
        self.showInspector = showInspector
        self.connectMac = connectMac
    }

    public var body: some View {
        VStack(spacing: 6) {
            if let page = current {
                GeometryReader { space in grid(page, size: space.size) }
                    .id(page.id)
                    .transition(.opacity)
                if isEditing { hint }
                strip(page)
            }
        }
        .padding(.horizontal, margin).padding(.top, margin).padding(.bottom, 6)
        .overlay(alignment: .bottom) {
            // Fica por cima da barra de páginas, e não das teclas; tocar fecha-o.
            if let notice = feedback.notice {
                NoticeView(notice: notice, dismiss: feedback.dismissNotice, act: act)
                    .padding(.horizontal, margin).padding(.bottom, 4)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background { PanelBackground().ignoresSafeArea() }
        .animation(.easeOut(duration: 0.16), value: current?.id)
        .animation(.easeOut(duration: 0.2), value: feedback.notice)
        .onAppear {
            trail = [pageID]
            feedback.update(from: [:], to: outcomes.filter { $0.value == .running })
        }
        .onChange(of: outcomes) { old, new in
            feedback.update(from: old, to: new)
            if let tile = pendingSteps?.tile, let status = new[tile]?.status, status == .failed || status == .warning { stopSteps() }
        }
        .onChange(of: pageID) {
            drag = nil
            selection = nil
            // Mudança vinda de fora (por exemplo, a app ativa no Mac): o caminho de volta recomeça.
            if trail.last != pageID { trail = [pageID] }
        }
        .onChange(of: isEditing) {
            drag = nil
            stopSteps()
            if feedback.notice?.action == .undo { feedback.dismissNotice() }
            if !isEditing { selection = nil; focus = nil }
        }
        // Ao entrar em edição o sistema foca a primeira peça; isso não conta como escolha.
        .onChange(of: focus) { old, new in if isEditing, old != nil, let new { selection = new } }
        .onChange(of: isSelectionGone) { if isSelectionGone { selection = nil } }
        .onChange(of: current?.id) { if let id = current?.id, id != pageID { pageID = id } }
        .onDisappear(perform: stopSteps)
    }

    /// Folga à volta da grelha; também deixa espaço às pegas de edição.
    private var margin: CGFloat { max(16, theme.spacing) }
    /// Quanto as pegas saem da grelha quando a página desliza. Menos do que a margem, para o conteúdo não passar sob a barra de cima.
    private static let handleRoom: CGFloat = 14

    /// Apagada por outro caminho: pelo inspetor, ao anular ou no outro aparelho.
    private var isSelectionGone: Bool {
        selection.map { id in !store.deck.tiles.contains { $0.id == id } } ?? false
    }

    /// Uma só linha, sempre presente a editar, para a grelha não saltar ao escolher.
    private var hint: some View {
        Text(selection == nil ? Self.startHint : text("Drag to move. Drag a corner to resize."))
            .font(theme.font(.subheadline)).lineLimit(1).minimumScaleFactor(0.6)
            .modifier(PanelCaption())
            .frame(height: 20)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private static var startHint: String {
        #if os(macOS)
        text("Click to change, drag to move, − to delete.")
        #else
        text("Tap to change, drag to move, − to delete.")
        #endif
    }

    // MARK: Grelha

    private func grid(_ page: Page, size: CGSize) -> some View {
        let tiles = store.tiles(on: page.id)
        let layout = PanelGrid(page: page, tiles: tiles, size: size, spacing: theme.spacing, keepsLayout: isEditing)
        let board = ZStack(alignment: .topLeading) {
            Color.clear.contentShape(.rect)
                .onTapGesture { if isEditing { selection = nil; focus = nil } }
                .modifier(PageSwipe(swipe: swipe, isEnabled: !isEditing, turn: turnPage))
                .accessibilityHidden(true)
            if isEditing {
                EmptyCells(grid: layout, taken: tiles.map(\.frame)).stroke(theme.textOnBackground.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .allowsHitTesting(false)
            }
            if let drag { dropTarget(drag, in: layout) }
            ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                if let frame = drag?.displaced?[tile.id] ?? layout.frames[tile.id] {
                    place(tile, at: frame, in: layout, page: page, tiles: tiles, readingOrder: index)
                }
            }
        }
        .frame(width: layout.content.width, height: layout.content.height, alignment: .topLeading)
        .coordinateSpace(EditableTile<EmptyView>.space)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(page.name)

        return Group {
            if layout.content.height > size.height + 0.5 {
                ScrollView { board.padding(Self.handleRoom) }
                    .scrollDisabled(drag != nil)
                    .padding([.horizontal, .top], -Self.handleRoom).padding(.bottom, -6)
            } else {
                board
            }
        }
        .overlay { if tiles.isEmpty { emptyPage } }
    }

    @ViewBuilder private func place(_ tile: Tile, at frame: GridFrame, in layout: PanelGrid, page: Page, tiles: [Tile], readingOrder: Int) -> some View {
        let moving = drag?.id == tile.id ? drag : nil
        let isResizing = moving != nil && moving?.handle != .body
        // A redimensionar, a peça assume já o tamanho final; a mover, segue o dedo.
        let rect = layout.rect(isResizing ? moving?.target ?? frame : frame)
        let offset = moving?.handle == .body ? moving?.translation ?? .zero : .zero
        Group {
            if isEditing {
                EditableTile(
                    tile: tile, isSelected: selection == tile.id, isDragged: moving != nil,
                    otherPages: store.deck.pages.filter { $0.id != page.id },
                    select: { selection = tile.id; focus = tile.id },
                    drag: { handle, translation in dragged(tile, handle, translation, in: layout, page: page, tiles: tiles) },
                    drop: { drop(tile.id) },
                    cancel: { handle in if drag?.id == tile.id, drag?.handle == handle { drag = nil } },
                    command: { run($0, on: tile, page: page, tiles: tiles) }
                ) { content(tile, frame: frame) }
                .focused($focus, equals: tile.id)
            } else {
                content(tile, frame: frame).contextMenu { menu(tile, page: page, tiles: tiles) }
            }
        }
        // A peça escolhida é desenhada por cima, mas lê-se no seu lugar.
        .accessibilitySortPriority(Double(tiles.count - readingOrder))
        .frame(width: rect.width, height: rect.height)
        .scaleEffect(moving?.handle == .body && !reduceMotion ? 1.04 : 1)
        .offset(x: rect.minX + offset.width, y: rect.minY + offset.height)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: isResizing ? moving?.target : frame)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: moving == nil)
        .zIndex(moving != nil ? 2 : selection == tile.id ? 1 : 0)
    }

    @ViewBuilder private func content(_ tile: Tile, frame: GridFrame) -> some View {
        switch tile.content {
        case .key(let key):
            KeyView(key: key, isOn: isOn(key.action), outcome: feedback.shown[tile.id], assets: assets,
                    pressed: { swipe.isActive = false; KeyFeedback.shared.press(theme, overrides) },
                    action: { if !swipe.isActive { activate(tile, key.action) } })
                .modifier(PageSwipe(swipe: swipe, isEnabled: !isEditing, turn: turnPage))
        case .widget(let widget):
            WidgetView(tile: widget, size: frame, id: tile.id)
        }
    }

    /// Toque longo ou botão direito, no uso normal.
    @ViewBuilder private func menu(_ tile: Tile, page: Page, tiles: [Tile]) -> some View {
        Button(text("Edit"), systemImage: "pencil") { edit(tile) }
        if case .key(let key) = tile.content {
            let isApp = if case .openApp = key.action { true } else { false }
            Button(isApp ? text("Change App") : text("Change Action"), systemImage: "arrow.triangle.2.circlepath") { edit(tile); showInspector() }
        }
        Divider()
        Button(text("Delete"), systemImage: "trash", role: .destructive) {
            run(.delete, on: tile, page: page, tiles: tiles)
            feedback.tell(.deleted(tile.spokenTitle))
        }
    }

    private func edit(_ tile: Tile) {
        isEditing = true
        selection = tile.id
    }

    private func dropTarget(_ drag: TileDrag, in layout: PanelGrid) -> some View {
        let rect = layout.rect(drag.target), fits = drag.displaced != nil
        return RoundedRectangle(cornerRadius: 12)
            .fill(theme.textOnBackground.opacity(fits ? 0.22 : 0.08))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(theme.textOnBackground, style: StrokeStyle(lineWidth: 3, dash: fits ? [] : [7, 6])) }
            .overlay { if !fits { Image(systemName: "nosign").font(.largeTitle.bold()).modifier(PanelCaption()) } }
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
            // Sem espaço, o aviso tem de ficar por cima da peça que o dedo leva.
            .zIndex(fits ? 0 : 3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var emptyPage: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.2x2").font(.system(size: 44, weight: .light)).accessibilityHidden(true)
            Text(text("This page is empty")).font(theme.font(.title2))
            if isEditing {
                Text(text("Add a key or a widget to start.")).font(theme.font(.body))
            } else {
                Button { isEditing = true } label: {
                    Text(text("Edit Page")).font(theme.font(.headline)).foregroundStyle(theme.background)
                        .padding(.horizontal, 22).frame(minHeight: 44)
                        .background(theme.textOnBackground, in: .capsule)
                }
                .buttonStyle(.plain)
            }
        }
        .multilineTextAlignment(.center)
        .modifier(PanelCaption())
        .padding(24)
        .background { if isEditing { RoundedRectangle(cornerRadius: 20).fill(theme.background) } }
        .padding()
    }

    // MARK: Editar

    private func dragged(_ tile: Tile, _ handle: TileDrag.Handle, _ translation: CGSize, in layout: PanelGrid, page: Page, tiles: [Tile]) {
        if drag == nil {
            drag = TileDrag(id: tile.id, handle: handle, target: tile.frame)
            selection = tile.id
        }
        guard drag?.id == tile.id, drag?.handle == handle else { return }
        let (x, y) = layout.steps(translation)
        let changes: [TileChange] = switch handle {
        case .body: [.move(columns: x, rows: y)]
        case .start: [.resizeFromStart(columns: x, rows: 0), .resize(columns: 0, rows: y)]
        case .end: [.resize(columns: x, rows: y)]
        }
        let target = changes.reduce(tile.frame) { $1.applied(to: $0, columns: page.columns, rows: page.rows) }
        if target != drag?.target {
            drag?.target = target
            drag?.displaced = rearranged(tile, to: target, in: page, tiles: tiles)
        }
        drag?.translation = translation
    }

    private func drop(_ id: UUID) {
        guard let done = drag, done.id == id else { return }
        drag = nil
        guard var tile = store.deck.tiles.first(where: { $0.id == id }) else { return }
        guard done.displaced != nil else { return feedback.tell(.noRoom) }
        guard tile.frame != done.target else { return }
        tile.frame = done.target
        store.upsert(tile)
    }

    private func run(_ command: TileCommand, on tile: Tile, page: Page, tiles: [Tile]) {
        switch command {
        case .change(let change):
            var moved = tile
            moved.frame = TileChange.step(change, on: tile.frame, columns: page.columns, rows: page.rows)
            guard moved.frame != tile.frame else { return feedback.tell(.edge) }
            guard rearranged(tile, to: moved.frame, in: page, tiles: tiles) != nil else { return feedback.tell(.noRoom) }
            store.upsert(moved)
        case .duplicate:
            let copy = Tile(pageID: page.id, frame: tile.frame, content: tile.content, stamp: tile.stamp)
            store.upsert(copy)
            selection = copy.id
        case .delete:
            selection = nil
            store.deleteTile(tile.id)
        case .moveTo(let destination):
            var moved = tile
            moved.pageID = destination
            selection = nil
            store.upsert(moved)
        case .open(let page):
            open(page)
        }
    }

    // MARK: Agir

    private func activate(_ tile: Tile, _ action: DeckAction) {
        feedback.clear(tile.id)
        stopSteps()
        switch action {
        case .none: feedback.tell(.noAction)
        case .openPage(let id): open(id)
        case .goBack: goBack()
        case .openOnPad(let address, _): openHere(address, tile.id)
        case .sequence:
            let steps = action.flattened
            guard !steps.isEmpty else { return feedback.tell(.noAction) }
            let needsMac = steps.contains { !$0.action.isLocal }
            if needsMac { send(tile, action) }
            // Os passos que mudam de página são deste aparelho; o Mac salta-os. Sem Mac, a sequência para no primeiro passo.
            if steps.contains(where: \.action.isLocal), !needsMac || data.isConnected { follow(steps, of: tile.id) }
        default: send(tile, action)
        }
    }

    /// Abre uma app deste iPad. O sistema só diz se conseguiu.
    private func openHere(_ address: String, _ tile: UUID) {
        #if os(macOS)
        feedback.tell(.onlyOnPad)
        #else
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), !["file", "javascript", "data"].contains(scheme) else {
            return feedback.show(.failed(.invalidURL), on: tile, notice: .padAppMissing)
        }
        openURL(url) { opened in if !opened { feedback.show(.failed(.appNotFound), on: tile, notice: .padAppMissing) } }
        #endif
    }

    private func send(_ tile: Tile, _ action: DeckAction) {
        if !data.isConnected { feedback.show(.failed(.notConnected), on: tile.id, notice: connectMac == nil ? nil : .needsMac) }
        perform(tile, action)
    }

    private func follow(_ steps: [ActionStep], of tile: UUID) {
        pendingSteps = (tile, Task {
            for step in steps {
                if Task.isCancelled { return }
                switch step.action {
                case .openPage(let id): open(id)
                case .goBack: goBack()
                case .openOnPad(let address, _): openHere(address, tile)
                default: break
                }
                if step.delayAfter > 0 { try? await Task.sleep(for: .seconds(step.delayAfter)) }
            }
            pendingSteps = nil
        })
    }

    private func act(_ action: PanelNotice.Action) {
        feedback.dismissNotice()
        switch action {
        case .undo: store.undo()
        case .connectMac: connectMac?()
        }
    }

    private func stopSteps() {
        pendingSteps?.task.cancel()
        pendingSteps = nil
    }

    /// Só interruptores com estado conhecido; sem ligação, não se mostra um estado que pode já não ser verdade.
    private func isOn(_ action: DeckAction) -> Bool {
        guard data.isConnected, let mac = data.mac else { return false }
        return switch action {
        case .volume(.toggleMute): mac.isMuted == true
        case .toggleMicMute: mac.isMicMuted == true
        case .toggleKeepAwake: mac.keepsAwake
        default: false
        }
    }

    private var assets: (AssetKey) -> Data? { data.assets }

    private var overrides: ThemeOverrides {
        let appearance = store.deck.appearance
        #if os(macOS)
        return appearance.linked ? appearance.pad.overrides : appearance.mac.overrides
        #else
        return appearance.pad.overrides
        #endif
    }

    // MARK: Páginas

    /// A página pedida ou, se já não existir, a primeira.
    private var current: Page? { store.deck.pages.first { $0.id == pageID } ?? store.rootPages().first }

    private func parent(of page: Page) -> UUID? {
        page.parentID.flatMap { id in store.childPages(of: id).contains { $0.id == page.id } ? id : nil }
    }

    private func siblings(of page: Page) -> [Page] {
        parent(of: page).map(store.childPages(of:)) ?? store.rootPages()
    }

    @ViewBuilder private func strip(_ page: Page) -> some View {
        let pages = siblings(of: page), children = isEditing ? store.childPages(of: page.id) : []
        let canGoBack = previous(to: page) != nil
        if isEditing || pages.count > 1 || canGoBack {
            PageStrip(pages: pages, children: children, current: page.id, canGoBack: canGoBack, assets: assets,
                      open: { id in if children.contains(where: { $0.id == id }) { open(id) } else { jump(to: id) } }, goBack: goBack,
                      add: isEditing ? { jump(to: store.addPage(named: text("New Page"))) } : nil)
        }
    }

    /// Abre a partir de uma tecla: "voltar" regressa aqui.
    private func open(_ id: UUID) {
        guard store.deck.pages.contains(where: { $0.id == id }) else { return feedback.tell(.missingPage) }
        guard id != pageID else { return }
        trail.append(id)
        pageID = id
    }

    /// Escolhida na barra de páginas: não há para onde voltar, a não ser à página que a contém.
    private func jump(to id: UUID) {
        trail = [id]
        pageID = id
    }

    private func previous(to page: Page) -> UUID? {
        trail.dropLast().last { id in id != page.id && store.deck.pages.contains { $0.id == id } } ?? parent(of: page)
    }

    private func goBack() {
        guard let page = current, let target = previous(to: page) else { return feedback.tell(.firstPage) }
        trail = trail.lastIndex(of: target).map { Array(trail[...$0]) } ?? [target]
        pageID = target
    }

    private func turnPage(_ step: Int) {
        guard let page = current else { return }
        let pages = siblings(of: page)
        guard let index = pages.firstIndex(where: { $0.id == page.id }), pages.indices.contains(index + step) else { return }
        jump(to: pages[index + step].id)
    }
}

extension DeckAction {
    /// Passos de uma sequência, com as sequências interiores abertas.
    var flattened: [ActionStep] {
        guard case .sequence(let steps) = self else { return [ActionStep(action: self)] }
        return steps.flatMap { step in
            guard case .sequence = step.action else { return [step] }
            var inner = step.action.flattened
            if let last = inner.indices.last { inner[last].delayAfter += step.delayAfter }
            return inner
        }
    }
}

private extension PanelNotice {
    static var noAction: PanelNotice { .init(symbol: "hand.tap", title: text("This key does nothing yet"), advice: text("Edit the panel and choose an action for it.")) }
    static var onlyOnPad: PanelNotice { .init(symbol: "ipad.landscape", title: text("This key is for the iPad"), advice: text("Tap it on the iPad to open the app there.")) }
    static var padAppMissing: PanelNotice { .init(symbol: "ipad.landscape", title: text("The iPad didn’t open this app"), advice: text("It may not be installed on this iPad. Edit the key to choose another.")) }
    static var missingPage: PanelNotice { .init(title: text("Page not found"), advice: text("It was deleted. Edit the key to choose another page.")) }
    static var firstPage: PanelNotice { .init(symbol: "arrow.uturn.backward", title: text("Nothing to go back to"), advice: text("You’re already on the first page.")) }
    static var noRoom: PanelNotice { .init(symbol: "square.grid.3x3.fill", title: text("No room here"), advice: text("Make another key smaller, or add rows to the page.")) }
    static var needsMac: PanelNotice { .init(symbol: "wifi.slash", title: text("This key needs a Mac"), advice: text("Connect one to use it."), action: .connectMac) }
    static func deleted(_ title: String) -> PanelNotice { .init(symbol: "trash", title: text("“\(title)” deleted"), advice: text("You can still bring it back."), action: .undo) }
    static var edge: PanelNotice { .init(symbol: "square.dashed", title: text("That’s the limit"), advice: text("This key can’t go any further in that direction.")) }
}

/// Contornos das células livres, visíveis a editar.
private struct EmptyCells: Shape {
    let grid: PanelGrid
    let taken: [GridFrame]

    func path(in _: CGRect) -> Path {
        var path = Path()
        for row in 0..<grid.rows {
            for column in 0..<grid.columns {
                let cell = GridFrame(column: column, row: row)
                if !taken.contains(where: cell.intersects) { path.addRoundedRect(in: grid.rect(cell).insetBy(dx: 2, dy: 2), cornerSize: CGSize(width: 12, height: 12)) }
            }
        }
        return path
    }
}

/// Deslize em curso: enquanto dura, levantar o dedo não aciona a tecla.
@MainActor private final class Swipe { var isActive = false }

/// Deslizar para mudar de página, no iPad. Não se aplica aos widgets, que podem ter controlos de arrastar.
private struct PageSwipe: ViewModifier {
    let swipe: Swipe
    let isEnabled: Bool
    let turn: (Int) -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onChanged { if abs($0.translation.width) > abs($0.translation.height) { swipe.isActive = true } }
                .onEnded { value in
                    let x = value.translation.width
                    if swipe.isActive, abs(x) > 70, abs(x) > abs(value.translation.height) * 1.5 { turn(x < 0 ? 1 : -1) }
                    // A tecla só decide depois deste instante.
                    Task { swipe.isActive = false }
                },
            isEnabled: isEnabled)
        #else
        content
        #endif
    }
}
