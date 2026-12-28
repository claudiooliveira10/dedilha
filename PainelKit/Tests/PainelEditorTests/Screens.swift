#if os(macOS)
import AppKit
import Observation
import PainelModel
import PainelStore
import PainelThemes
import PainelWidgets
import SwiftUI
import Testing
@testable import PainelEditor

/// Imagens dos ecrãs do editor, para rever à vista. Só correm com EDITOR_OUT=<pasta>; as janelas nunca aparecem no ecrã.
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["EDITOR_OUT"] != nil)) struct Screens {
    private let out = URL(filePath: ProcessInfo.processInfo.environment["EDITOR_OUT"] ?? "/dev/null")
    private let store = DeckStore.demo()
    private let catalog = MacCatalog(apps: [("com.apple.Notes", "Notes"), ("com.apple.Safari", "Safari"), ("com.apple.mail", "Mail"), ("com.apple.Maps", "Maps"), ("com.apple.Music", "Music")].map { MacApp(bundleID: $0.0, name: $0.1) },
                                     shortcuts: ["Example Shortcut"], image: { key in
        guard case .appIcon(let id) = key, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        icon.size = NSSize(width: 128, height: 128)
        return icon.tiffRepresentation
    }, storeImage: { _ in "" })

    private func shoot(_ view: some View, _ name: String, _ width: CGFloat, _ height: CGFloat, dark: Bool = false) async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.environment(WidgetData(defaults: UserDefaults(suiteName: "PainelEditorTests")!)).frame(width: width, height: height).background(Color(nsColor: .windowBackgroundColor)))
        window.contentView = host
        for _ in 0..<4 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(150)) }
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: out.appending(path: "\(name).png"))
        window.close()
    }

    private func use(_ theme: String) {
        var appearance = store.deck.appearance
        appearance[.mac] = ThemeSelection(themeID: theme)
        store.setAppearance(appearance)
    }

    private func tile(_ matches: (TileContent) -> Bool) throws -> UUID { try #require(store.deck.tiles.first { matches($0.content) }).id }

    @Test func gallery() async throws {
        for (theme, dark) in [("azulejo", false), ("trovoada", true)] {
            use(theme)
            try await shoot(ThemeGallery(store: store, target: .mac), "galeria-\(theme)", 1100, 1500, dark: dark)
        }
        try await shoot(ThemeGallery(store: store, target: .mac), "galeria-estreita", 620, 1100)
    }

    @Test func inspectors() async throws {
        let app = try tile { if case .key(let key) = $0, case .openApp = key.action { true } else { false } }
        let sequence = try tile { if case .key(let key) = $0, case .sequence = key.action { true } else { false } }
        let widget = try tile { if case .widget(let widget) = $0 { widget.kind == .pomodoro } else { false } }
        for (index, theme) in ["azulejo", "vitral", "favo-aberto", "geada", "cortina-de-veludo", "distinto-noite"].enumerated() {
            use(theme)
            let id = [app, sequence, widget][index % 3]
            try await shoot(TileInspector(store: store, tileID: id, catalog: catalog), "tecla-\(index)-\(theme)", 320, 1000, dark: index > 2)
        }
        try await shoot(PageInspector(store: store, pageID: store.rootPages()[1].id, catalog: catalog), "pagina", 320, 760)
    }

    @Test func pickers() async throws {
        let page = store.rootPages()[0].id
        try await shoot(AddTileView(store: store, pageID: page, catalog: catalog), "juntar", 620, 700)
        for (name, icon) in [("simbolos", TileIcon.symbol("folder")), ("emoji", .emoji("😀")), ("apps", .app(bundleID: "com.apple.Notes"))] {
            try await shoot(IconPicker(catalog: catalog, icon: .constant(icon)), "icone-\(name)", 560, 600)
        }
        let steps = [ActionStep(action: .openApp(bundleID: "com.apple.Notes", name: "Notes"), delayAfter: 1.5), ActionStep(action: .volume(.set(0.2))), ActionStep(action: .openURL(""))]
        try await shoot(SequenceEditor(steps: .constant(steps), store: store, catalog: catalog), "sequencia", 500, 460)
    }

    @Test func editors() async throws {
        use("contrabaixo")
        try await shoot(NavigationStack { ThemeAdjustments(store: store, target: .mac) }, "ajustes", 960, 900)
        for (id, dark) in [("labirinto", false), ("obsidiana", true), ("merengue", false)] {
            let theme = try #require(ThemeCatalog.shared.theme(id: id))
            var custom = theme.copy(named: theme.displayName, stamp: store.deck.appearance.stamp)
            if id == "merengue" { custom.theme.palette.text = custom.theme.palette.key2; custom.theme.palette.border = custom.theme.palette.background }
            store.upsert(custom)
            try await shoot(NavigationStack { ThemeEditor(store: store, id: custom.id, target: .mac) }, "editor-\(id)", id == "merengue" ? 620 : 1000, 1500, dark: dark)
        }
    }

    /// A amostra está atrás do botão: confirma que um clique no cartão e outro numa opção chegam mesmo ao botão.
    @Test func clicksReachTheButtons() async throws {
        use("azulejo")
        let strip = Choice()
        let view = VStack(spacing: 0) {
            Button { strip.control = true } label: { Text(verbatim: "x").frame(width: 620, height: 30).contentShape(.rect) }.buttonStyle(.plain)
            OptionStrip(title: "", options: KeyShape.allCases, selection: Binding(get: { strip.value }, set: { strip.value = $0 }), preview: { _ in ThemeCatalog.shared.themes[0].resolved(increasedContrast: false) }).frame(height: 130)
            ThemeGallery(store: store, target: .mac)
        }
        let window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 1260), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view.frame(width: 620, height: 1260))
        window.contentView = host
        // Fora da área visível: sem estar na lista de janelas, o SwiftUI ignora os cliques.
        window.setFrameOrigin(NSPoint(x: -9_000, y: -9_000))
        window.orderBack(nil)
        for _ in 0..<4 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(150)) }
        func click(_ x: CGFloat, _ top: CGFloat) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 1260 - top), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                try await Task.sleep(for: .milliseconds(60))
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        // Botão simples de controlo: se este falhar, é o ensaio que não funciona, e não o editor.
        try await click(300, 15)
        try #require(strip.control)
        try await click(140, 110)
        #expect(strip.value != nil)
        for top in stride(from: 730, to: 1030, by: 60) where store.deck.appearance.mac.themeID == "azulejo" { try await click(302, CGFloat(top)) }
        #expect(store.deck.appearance.mac.themeID == "porcelana")
        window.close()
    }

    /// Aceita cliques sem estar no ecrã nem tirar o foco a ninguém.
    private final class KeyWindow: NSWindow { override var isKeyWindow: Bool { true } }

    @MainActor @Observable final class Choice { var value: KeyShape?; var control = false }
}
#endif
