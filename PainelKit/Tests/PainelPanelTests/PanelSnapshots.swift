#if os(macOS)
import AppKit
import PainelModel
import PainelStore
import PainelThemes
import PainelWidgets
import SwiftUI
import Testing
@testable import PainelPanel

/// Imagens do painel em vários temas e tamanhos. Só corre com PAINEL_OUT=<pasta>.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["PAINEL_OUT"] != nil)) struct PanelSnapshots {
    private let out = URL(filePath: ProcessInfo.processInfo.environment["PAINEL_OUT"] ?? "/dev/null")

    private struct Scenario {
        var name: String, theme: String, size: CGSize
        var pageIndex = 0, isEditing = false, selected: Int?
        var outcomes: [Int: ActionOutcome] = [:]
        var isEmpty = false, contrast = false
    }

    private static let landscape = CGSize(width: 1194, height: 834), portrait = CGSize(width: 834, height: 1194)

    @Test func render() async throws {
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let failures: [Int: ActionOutcome] = [3: .done, 4: .running, 5: .failed(.notConnected), 6: .needsPermission(.automationMusic), 7: .failed(.appNotFound)]
        let all = ThemeCatalog.shared.themes
        /// Um tema por família, a começar por formas muito diferentes.
        let picks = ThemeCatalog.shared.families.compactMap { family in all.first { $0.family == family.id } }.map(\.id)
        var scenarios = picks.map { Scenario(name: "tema-\($0)", theme: $0, size: Self.landscape, outcomes: failures) }
        scenarios += ["veludo-ameixa", "obsidiana", "eclipse", "mare-funda", "farol", "traineira"].map { Scenario(name: "tema-\($0)", theme: $0, size: Self.landscape, outcomes: failures) }
        scenarios += [
            Scenario(name: "retrato", theme: picks[1], size: Self.portrait),
            Scenario(name: "retrato-13", theme: picks[4], size: CGSize(width: 1032, height: 1376), pageIndex: 2),
            Scenario(name: "split-metade", theme: picks[2], size: CGSize(width: 590, height: 834)),
            Scenario(name: "split-estreito", theme: picks[3], size: CGSize(width: 375, height: 834)),
            Scenario(name: "mac-pequena", theme: "nevoeiro", size: CGSize(width: 620, height: 400), pageIndex: 1),
            Scenario(name: "mac-grande", theme: "nevoeiro", size: CGSize(width: 1900, height: 1000), pageIndex: 3),
            Scenario(name: "editar", theme: picks[5], size: Self.landscape, pageIndex: 1, isEditing: true, selected: 4),
            Scenario(name: "editar-retrato", theme: picks[0], size: Self.portrait, isEditing: true, selected: 8),
            Scenario(name: "vazia", theme: picks[6], size: Self.landscape, isEmpty: true),
            Scenario(name: "vazia-editar", theme: picks[7], size: Self.landscape, isEditing: true, isEmpty: true),
            Scenario(name: "contraste", theme: picks[2], size: Self.landscape, outcomes: failures, contrast: true),
        ]
        for scenario in scenarios { try await render(scenario) }
    }

    private func render(_ scenario: Scenario) async throws {
        let store = DeckStore.demo()
        var page = store.rootPages()[scenario.pageIndex].id
        if scenario.isEmpty {
            let blank = Page(name: "Studio", icon: .symbol("paintpalette"), order: 9, stamp: Stamp(counter: 0, device: store.device))
            store.upsert(blank)
            page = blank.id
        }
        let tiles = store.tiles(on: page)
        let data = WidgetData(defaults: UserDefaults(suiteName: "painel-testes")!)
        data.isConnected = true
        var mac = MacState()
        mac.isMuted = true
        data.mac = mac
        let theme = resolveTheme(ThemeSelection(themeID: scenario.theme), custom: [], scheme: .light, increasedContrast: scenario.contrast)
        let outcomes = Dictionary(uniqueKeysWithValues: scenario.outcomes.map { (tiles[$0.key].id, $0.value) })
        let host = NSHostingView(rootView: Stage(store: store, page: page, isEditing: scenario.isEditing, selection: scenario.selected.map { tiles[$0].id }, outcomes: outcomes)
            .environment(data).environment(\.panelTheme, theme))
        host.frame = CGRect(origin: .zero, size: scenario.size)
        // Janela nunca mostrada: só para as vistas terem ciclo de vida.
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        for _ in 0..<6 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(70)) }
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: out.appending(path: "\(scenario.name).png"))
        window.close()
    }

    /// Entrega os resultados depois de aparecer, como acontece na app.
    private struct Stage: View {
        let store: DeckStore
        @State var page: UUID
        @State var isEditing: Bool
        @State var selection: UUID?
        let outcomes: [UUID: ActionOutcome]
        @State private var shown: [UUID: ActionOutcome] = [:]

        var body: some View {
            PanelView(store: store, page: $page, isEditing: $isEditing, selection: $selection, outcomes: shown) { _, _ in }
                .task { shown = outcomes }
        }
    }
}
#endif
