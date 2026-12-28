import AppKit
import PainelMacActions
import PainelStore
import UniformTypeIdentifiers

/// Perguntas e ficheiros que não dependem de haver uma janela aberta.
@MainActor enum Dialog {
    private static var isAskingAboutAddress = false

    static func tell(_ title: String, _ message: String) async {
        _ = await run { alert in
            alert.messageText = title
            alert.informativeText = message
        }
    }

    /// Return cancela: confirmar pede um clique.
    static func confirm(_ title: String, _ message: String, action: String, isDestructive: Bool = false) async -> Bool {
        await run { alert in
            alert.messageText = title
            alert.informativeText = message
            alert.addButton(withTitle: String(localized: "Cancel"))
            alert.addButton(withTitle: action).hasDestructiveAction = isDestructive
        } == .alertSecondButtonReturn
    }

    /// Um endereço que abre outra app. Um segundo pedido, com este ainda no ecrã, é recusado.
    /// O pedido vem do iPad: mostra-se por cima, sem tirar o teclado à app em uso.
    static func confirmAddress(_ url: URL) async -> AddressAnswer {
        guard !isAskingAboutAddress else { return .no }
        isAskingAboutAddress = true
        defer { isAskingAboutAddress = false }
        let address = url.absoluteString, shown = address.count > 300 ? address.prefix(300) + "…" : address[...]
        let app = NSWorkspace.shared.urlForApplication(toOpen: url).map { FileManager.default.displayName(atPath: $0.path(percentEncoded: false)) }
        var remembers = false
        let answer = await run(activating: false) { alert in
            alert.messageText = String(localized: "Open this address?")
            alert.informativeText = String(localized: "A key on your panel wants to open another app with:\n\n\(String(shown))")
            alert.addButton(withTitle: String(localized: "Cancel"))
            alert.addButton(withTitle: String(localized: "Open"))
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = String(localized: "Always open links to “\(app ?? url.scheme ?? "")” without asking")
        } then: { remembers = $0.suppressionButton?.state == .on }
        guard answer == .alertSecondButtonReturn else { return .no }
        return remembers ? .always : .once
    }

    /// O alerta corre fora da fila principal do Dispatch: dentro dela, a ligação ao iPad parava até haver resposta.
    private static func run(activating: Bool = true, _ configure: @escaping @MainActor (NSAlert) -> Void,
                            then read: @escaping @MainActor (NSAlert) -> Void = { _ in }) async -> NSApplication.ModalResponse {
        await withCheckedContinuation { continuation in
            RunLoop.main.perform {
                MainActor.assumeIsolated {
                    let alert = NSAlert()
                    configure(alert)
                    if activating { NSApp.activate() } else { alert.window.orderFrontRegardless() }
                    let response = alert.runModal()
                    read(alert)
                    continuation.resume(returning: response)
                }
            }
        }
    }

    // MARK: Exportar e importar

    static func exportPanel(_ store: DeckStore) async {
        if !store.missingImages().isEmpty {
            guard await confirm(String(localized: "Some images are missing"),
                                String(localized: "This Mac doesn’t have all the images in your panel yet, so the file won’t have them either. To include them, connect the iPad where you added them and export again."),
                                action: String(localized: "Export Anyway")) else { return }
        }
        do {
            let data = try store.exportData()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = String(localized: "\(AppInfo.name) Panel")
            guard await panel.answer() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
        } catch {
            await tell(String(localized: "The panel was not exported"), error.localizedDescription)
        }
    }

    static func importPanel(_ store: DeckStore) async {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard await panel.answer() == .OK, let url = panel.url,
              await confirm(String(localized: "Replace your panel?"),
                            String(localized: "All pages, keys and themes on this Mac and on connected iPads are replaced by the ones in “\(url.lastPathComponent)”. You can undo this until you quit.\n\nKeys in this file can open websites, run your shortcuts and copy text. Import only files you trust."),
                            action: String(localized: "Replace"), isDestructive: true) else { return }
        do {
            try store.importData(Data(contentsOf: url))
        } catch {
            await tell(String(localized: "The panel was not imported"), error.localizedDescription)
        }
    }

    static func restorePanel(_ store: DeckStore) async {
        guard await confirm(String(localized: "Restore the panel from before pairing?"),
                            String(localized: "It replaces the current panel on this Mac and on connected iPads. You can undo this until you quit."),
                            action: String(localized: "Restore"), isDestructive: true) else { return }
        store.restoreCopyBeforeJoining()
    }
}

extension NSSavePanel {
    /// Presa à janela em uso: solta, pode abrir noutro ecrã sem ninguém dar por ela.
    @MainActor func answer() async -> NSApplication.ModalResponse {
        NSApp.activate()
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return await begin() }
        return await beginSheetModal(for: window)
    }
}
