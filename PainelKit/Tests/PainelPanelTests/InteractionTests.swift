#if os(macOS)
import AppKit
import PainelModel
import PainelStore
import PainelThemes
import PainelWidgets
import SwiftUI
import Testing
@testable import PainelPanel

/// O painel real numa janela fora do ecrã, com eventos de rato e teclado entregues só a essa janela.
@MainActor @Suite(.serialized) struct InteractionTests {
    @Observable final class Model {
        var page: UUID
        var isEditing: Bool
        var selection: UUID?
        var outcomes: [UUID: ActionOutcome] = [:]
        @ObservationIgnored var performed: [DeckAction] = []
        @ObservationIgnored var asksToConnect = 0
        init(page: UUID, isEditing: Bool) { self.page = page; self.isEditing = isEditing }
    }

    private struct Host: View {
        @Bindable var model: Model
        let store: DeckStore
        let isPaired: Bool
        var body: some View {
            PanelView(store: store, page: $model.page, isEditing: $model.isEditing, selection: $model.selection, outcomes: model.outcomes,
                      connectMac: isPaired ? nil : { model.asksToConnect += 1 }) { model.performed.append($1) }
        }
    }

    /// Janela que se diz ativa sem nunca aparecer nem tirar o foco a outra app.
    private final class OffscreenWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    /// A app de testes nunca está ativa, e uma janela inativa ignora o primeiro clique em gestos.
    private final class FirstMouseView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    @MainActor private final class Rig {
        let store = DeckStore.demo(), model: Model, window: OffscreenWindow
        static let size = CGSize(width: 1194, height: 834)

        init(isEditing: Bool, isConnected: Bool = true, isPaired: Bool = true) {
            model = Model(page: store.rootPages()[0].id, isEditing: isEditing)
            let data = WidgetData(defaults: UserDefaults(suiteName: "painel-testes")!)
            data.isConnected = isConnected
            data.mac = MacState()
            let theme = resolveTheme(ThemeSelection(themeID: "nevoeiro"), custom: [], scheme: .light, increasedContrast: false)
            window = OffscreenWindow(contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: Self.size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = FirstMouseView(rootView: Host(model: model, store: store, isPaired: isPaired).environment(data).environment(\.panelTheme, theme))
            // Os gestos só funcionam numa janela que o sistema conhece.
            window.orderBack(nil)
        }

        isolated deinit { window.close() }

        func settle(_ milliseconds: Int = 400) async throws {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(milliseconds))
            window.contentView?.layoutSubtreeIfNeeded()
        }

        /// Centro de uma célula da grelha 6 × 4, em coordenadas da janela.
        func center(_ column: Double, _ row: Double) -> CGPoint {
            // A editar há mais uma linha de ajuda.
            let margin = 16.0, strip = 44.0 + 6 + 6 + (model.isEditing ? 26 : 0)
            let width = Self.size.width - margin * 2, height = Self.size.height - margin - strip
            return CGPoint(x: margin + (column + 0.5) * width / 6, y: Self.size.height - (margin + (row + 0.5) * height / 4))
        }

        /// Retângulo da célula, já sem o intervalo entre teclas.
        func cell(_ column: Double, _ row: Double) -> CGRect {
            let middle = center(column, row), next = center(column + 1, row + 1), gap = 14.0
            return CGRect(x: middle.x, y: middle.y, width: 0, height: 0).insetBy(dx: -(next.x - middle.x - gap) / 2, dy: -(middle.y - next.y - gap) / 2)
        }

        var scrollView: NSScrollView? {
            func find(_ view: NSView) -> NSScrollView? { (view as? NSScrollView) ?? view.subviews.lazy.compactMap(find).first }
            return window.contentView.flatMap(find)
        }

        /// Nome e ações de cada elemento, pela ordem do VoiceOver. Os nós do SwiftUI não declaram o protocolo de acessibilidade.
        func accessibilityElements() async throws -> [(label: String, actions: [String])] {
            func walk(_ node: NSObject) -> [(label: String, actions: [String])] {
                let children = node.value(forKey: "accessibilityChildrenInNavigationOrder") as? [NSObject] ?? []
                let actions = node.value(forKey: "accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? []
                return [(node.value(forKey: "accessibilityLabel") as? String ?? "", actions.map(\.name))] + children.flatMap(walk)
            }
            let view = try #require(window.contentView)
            // O SwiftUI só constrói a árvore depois de alguém a pedir.
            NSApplication.shared.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
            _ = walk(view)
            try await settle()
            return walk(view)
        }

        func mouse(_ type: NSEvent.EventType, _ point: CGPoint) throws {
            window.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)))
        }

        func click(_ point: CGPoint) async throws {
            try mouse(.leftMouseDown, point)
            try await settle(80)
            try mouse(.leftMouseUp, point)
            try await settle()
        }

        func drag(from start: CGPoint, to end: CGPoint, beforeDrop: () throws -> Void = {}) async throws {
            try mouse(.leftMouseDown, start)
            for step in 1...8 {
                let t = Double(step) / 8
                try mouse(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
                try await settle(30)
            }
            try beforeDrop()
            try mouse(.leftMouseUp, end)
            try await settle()
        }

        func snapshot(_ name: String) throws {
            guard let folder = ProcessInfo.processInfo.environment["PAINEL_OUT"], let view = window.contentView,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "\(name).png"))
        }

        func tile(_ column: Int, _ row: Int) throws -> Tile {
            try #require(store.tiles(on: model.page).first { $0.frame.column == column && $0.frame.row == row })
        }
        func frame(_ id: UUID) -> GridFrame? { store.tiles(on: model.page).first { $0.id == id }?.frame }
    }

    @Test func clickingAKeyRunsItOnce() async throws {
        let rig = Rig(isEditing: false)
        try await rig.settle()
        try await rig.click(rig.center(4, 3))
        #expect(rig.model.performed == [.volume(.up)])
    }

    @Test func pageKeysAndBackStayOnThisDevice() async throws {
        let rig = Rig(isEditing: false), home = rig.model.page
        try await rig.settle()
        try await rig.click(rig.center(0, 3))
        #expect(rig.model.page == rig.store.rootPages()[1].id && rig.model.performed.isEmpty)
        try await rig.click(CGPoint(x: 38, y: 28))
        #expect(rig.model.page == home)
    }

    @Test func draggingSwapsTheTwoKeys() async throws {
        let rig = Rig(isEditing: true)
        try await rig.settle()
        let safari = try rig.tile(0, 2), finder = try rig.tile(5, 2)
        try await rig.drag(from: rig.center(0, 2), to: rig.center(5, 2)) {
            #expect(rig.frame(safari.id) == safari.frame, "nada muda antes de largar")
            try rig.snapshot("arrastar")
        }
        #expect(rig.frame(safari.id) == finder.frame && rig.frame(finder.id) == safari.frame)
        #expect(rig.model.selection == safari.id && rig.model.performed.isEmpty)
        rig.store.undo()
        #expect(rig.frame(safari.id) == safari.frame && rig.frame(finder.id) == finder.frame)
    }

    @Test func aFullPageRefusesToGrowAKey() async throws {
        let rig = Rig(isEditing: true)
        try await rig.settle()
        let safari = try rig.tile(0, 2)
        try await rig.click(rig.center(0, 2))
        #expect(rig.model.selection == safari.id)
        let corner = CGPoint(x: rig.center(0.5, 2).x - 5, y: rig.center(0, 2.5).y + 5)
        try await rig.drag(from: corner, to: CGPoint(x: corner.x + 195, y: corner.y)) { try rig.snapshot("sem-espaco") }
        #expect(rig.frame(safari.id) == safari.frame)
    }

    @Test func theCornerHandleResizesIntoFreeSpace() async throws {
        let rig = Rig(isEditing: true)
        rig.store.deleteTile(try rig.tile(5, 3).id)
        let safari = try rig.tile(0, 2)
        try await rig.settle()
        try await rig.click(rig.center(0, 2))
        let corner = CGPoint(x: rig.center(0.5, 2).x - 5, y: rig.center(0, 2.5).y + 5)
        try await rig.drag(from: corner, to: CGPoint(x: corner.x + 195, y: corner.y)) { try rig.snapshot("redimensionar") }
        #expect(rig.frame(safari.id) == GridFrame(column: 0, row: 2, width: 2))
    }

    @Test func arrowKeysMoveTheSelectedKey() async throws {
        let rig = Rig(isEditing: true)
        try await rig.settle()
        #expect(rig.model.selection == nil, "entrar em edição não escolhe nada")
        let safari = try rig.tile(0, 2)
        try await rig.click(rig.center(0, 2))
        let arrow = String(UnicodeScalar(NSRightArrowFunctionKey)!)
        rig.window.sendEvent(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: rig.window.windowNumber, context: nil, characters: arrow, charactersIgnoringModifiers: arrow, isARepeat: false, keyCode: 124)))
        try await rig.settle()
        #expect(rig.frame(safari.id) == GridFrame(column: 1, row: 2))
    }

    @Test func withoutAConnectionTheKeySaysSo() async throws {
        let rig = Rig(isEditing: false, isConnected: false)
        try await rig.settle()
        try await rig.click(rig.center(4, 3))
        try rig.snapshot("sem-ligacao")
        #expect(rig.model.performed == [.volume(.up)])
    }

    @Test func theBadgeDeletesAtOnceAndUndoBringsItBack() async throws {
        let rig = Rig(isEditing: true)
        try await rig.settle()
        try rig.snapshot("distintivos")
        let safari = try rig.tile(0, 2), rect = rig.cell(0, 2)
        try await rig.click(CGPoint(x: rect.minX + 8, y: rect.maxY - 8))
        #expect(rig.frame(safari.id) == nil && rig.model.selection == nil)
        rig.store.undo()
        #expect(rig.frame(safari.id) == safari.frame)
    }

    @Test func theLeftHandleResizesFromTheBottomLeftCorner() async throws {
        let rig = Rig(isEditing: true)
        rig.store.deleteTile(try rig.tile(0, 2).id)
        let mail = try rig.tile(1, 2)
        try await rig.settle()
        try await rig.click(rig.center(1, 2))
        let rect = rig.cell(1, 2), corner = CGPoint(x: rect.minX, y: rect.minY)
        try await rig.drag(from: corner, to: CGPoint(x: corner.x - 195, y: corner.y))
        #expect(rig.frame(mail.id) == GridFrame(column: 0, row: 2, width: 2))
    }

    @Test func deletingElsewhereClearsTheSelection() async throws {
        let rig = Rig(isEditing: true)
        try await rig.settle()
        try await rig.click(rig.center(0, 2))
        rig.store.deleteTile(try #require(rig.model.selection))
        try await rig.settle()
        #expect(rig.model.selection == nil)
    }

    @Test func holdingTheMouseStillRunsTheKeyOnlyOnce() async throws {
        let rig = Rig(isEditing: false), key = rig.center(4, 3)
        try await rig.settle()
        try rig.mouse(.leftMouseDown, key)
        try await rig.settle(900)
        try rig.mouse(.leftMouseUp, key)
        try await rig.settle()
        #expect(rig.model.performed == [.volume(.up)])
    }

    @Test func withoutAPairedMacTheNoticeOffersToConnect() async throws {
        let rig = Rig(isEditing: false, isConnected: false, isPaired: false)
        try await rig.settle()
        try await rig.click(rig.center(4, 3))
        try rig.snapshot("sem-mac")
        try await rig.click(CGPoint(x: 700, y: 38))
        #expect(rig.model.asksToConnect == 1)
    }

    /// Numa página comprida, o que sai da área tem de ficar cortado, e não por cima da barra ou das páginas.
    @Test func aLongPageDoesNotSpillOverThePageStrip() async throws {
        let rig = Rig(isEditing: true)
        var page = rig.store.rootPages()[0]
        page.rows = 18
        rig.store.upsert(page)
        try await rig.settle()
        try rig.snapshot("comprida")
        let scroll = try #require(rig.scrollView)
        let frame = scroll.convert(scroll.bounds, to: nil)
        #expect(scroll.contentView.clipsToBounds && frame.minY >= 6 + 44 + 20 + 6 && frame.maxY < Rig.size.height)
    }

    /// A peça escolhida desenha-se por cima, mas lê-se no seu lugar; e todas se podem mandar para outra página.
    @Test func voiceOverKeepsTheReadingOrderAndReachesOtherPages() async throws {
        let rig = Rig(isEditing: true)
        try await rig.settle()
        try await rig.click(rig.center(0, 2))
        let tiles = rig.store.tiles(on: rig.model.page), other = rig.store.rootPages()[1].name
        let elements = try await rig.accessibilityElements().filter { !$0.actions.isEmpty }
        #expect(elements.map(\.label) == tiles.map(\.spokenTitle))
        #expect(elements.allSatisfy { $0.actions.contains { $0.contains(other) } })
    }
}
#endif
