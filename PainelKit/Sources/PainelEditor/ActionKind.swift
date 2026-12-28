import Foundation
import PainelModel
import PainelStore

/// Tipos de ação tal como se escolhem no editor.
enum ActionKind: String, CaseIterable, Identifiable {
    case none, app, website, padApp, shortcut, copyText
    case media, volume, micMute
    case keepAwake, screenshot, screenSaver
    case page, back, sequence

    var id: Self { self }

    static let groups: [[ActionKind]] = [[.none], [.app, .website, .shortcut, .copyText], [.padApp], [.media, .volume, .micMute], [.keepAwake, .screenshot, .screenSaver], [.page, .back], [.sequence]]
    /// Dentro de uma sequência só entra o que o Mac executa; o Mac salta as mudanças de página.
    static let stepGroups: [[ActionKind]] = [groups[1], groups[3], groups[4]]

    init(_ action: DeckAction) {
        self = switch action {
        case .none: .none
        case .openApp: .app
        case .openURL: .website
        case .openOnPad: .padApp
        case .runShortcut: .shortcut
        case .copyText: .copyText
        case .media: .media
        case .volume: .volume
        case .toggleMicMute: .micMute
        case .toggleKeepAwake: .keepAwake
        case .openScreenshotTool: .screenshot
        case .startScreenSaver: .screenSaver
        case .openPage: .page
        case .goBack: .back
        case .sequence: .sequence
        }
    }

    var title: String {
        switch self {
        case .none: loc("Nothing")
        case .app: loc("Open App")
        case .website: loc("Open Link")
        case .padApp: loc("Open iPad App")
        case .shortcut: loc("Run Shortcut")
        case .copyText: loc("Copy Text")
        case .media: loc("Music Control")
        case .volume: loc("Volume")
        case .micMute: loc("Mute Microphone")
        case .keepAwake: loc("Keep Mac Awake")
        case .screenshot: loc("Screenshot Tool")
        case .screenSaver: loc("Screen Saver")
        case .page: loc("Open Page")
        case .back: loc("Go Back")
        case .sequence: loc("Sequence")
        }
    }

    var symbol: String {
        switch self {
        case .none: "square.dashed"
        case .app: "app"
        case .website: "globe"
        case .padApp: "ipad.landscape"
        case .shortcut: "square.stack.3d.up"
        case .copyText: "doc.on.clipboard"
        case .media: "playpause"
        case .volume: "speaker.wave.2"
        case .micMute: "mic.slash"
        case .keepAwake: "cup.and.saucer"
        case .screenshot: "camera.viewfinder"
        case .screenSaver: "sparkles.tv"
        case .page: "rectangle.on.rectangle"
        case .back: "arrow.uturn.backward"
        case .sequence: "list.number"
        }
    }

    /// Ação inicial, por completar quando precisa de uma escolha. `page` serve para `openPage`.
    func newAction(page: UUID?) -> DeckAction {
        switch self {
        case .none: .none
        case .app: .openApp(bundleID: "", name: "")
        case .website: .openURL("")
        case .padApp: .openOnPad(address: "", name: "")
        case .shortcut: .runShortcut(name: "", input: nil)
        case .copyText: .copyText("")
        case .media: .media(.playPause)
        case .volume: .volume(.toggleMute)
        case .micMute: .toggleMicMute
        case .keepAwake: .toggleKeepAwake
        case .screenshot: .openScreenshotTool
        case .screenSaver: .startScreenSaver
        case .page: page.map(DeckAction.openPage) ?? .none
        case .back: .goBack
        case .sequence: .sequence([])
        }
    }
}

extension DeckAction {
    /// O Mac executa no máximo 50 ações por toque, e a própria sequência conta como uma.
    static let maxSteps = 49

    func suggestedTitle(pages: [Page]) -> String {
        switch self {
        case .none: loc("New Key")
        case .openApp(_, let name): name.isEmpty ? ActionKind.app.title : name
        case .openURL(let text): URL(string: text)?.host()?.replacing(/^www\./, with: "") ?? ActionKind.website.title
        case .openOnPad(_, let name): name.isEmpty ? ActionKind.padApp.title : name
        case .runShortcut(let name, _): name.isEmpty ? ActionKind.shortcut.title : name
        case .media(let command): command.title
        case .volume(let command): command.title
        case .openPage(let id): pages.first { $0.id == id }?.name ?? ActionKind.page.title
        case .copyText, .toggleMicMute, .toggleKeepAwake, .openScreenshotTool, .startScreenSaver, .goBack, .sequence: ActionKind(self).title
        }
    }

    func suggestedIcon(pages: [Page]) -> TileIcon {
        switch self {
        case .openApp(let bundleID, _) where !bundleID.isEmpty: .app(bundleID: bundleID)
        case .openOnPad(let address, _): .symbol(PadApp.named(address)?.symbol ?? ActionKind.padApp.symbol)
        case .media(let command): .symbol(command.symbol)
        case .volume(let command): .symbol(command.symbol)
        case .openPage(let id): pages.first { $0.id == id }?.icon ?? .symbol(ActionKind.page.symbol)
        default: .symbol(ActionKind(self).symbol)
        }
    }

    /// O que falta para a ação funcionar; `nil` se está completa.
    func problem(pages: [Page]) -> String? {
        switch self {
        case .openApp(let bundleID, _): return bundleID.isEmpty ? loc("Choose an app.") : nil
        case .openURL(let text): return LinkCheck(text).problem
        case .openOnPad(let address, _): return address.isEmpty ? loc("Choose an app.") : LinkCheck(address).problem
        case .runShortcut(let name, _): return name.isEmpty ? loc("Choose a shortcut or type its name.") : nil
        case .copyText(let text): return text.isEmpty ? loc("Type the text to copy.") : nil
        case .openPage(let id): return pages.contains { $0.id == id } ? nil : loc("This page no longer exists. Choose another.")
        case .sequence(let steps):
            if steps.isEmpty { return loc("Add at least one step.") }
            guard let index = steps.firstIndex(where: { $0.action.problem(pages: pages) != nil }) else { return nil }
            return loc("Step \(index + 1) is not complete.")
        case .none, .media, .volume, .toggleMicMute, .toggleKeepAwake, .openScreenshotTool, .startScreenSaver, .goBack: return nil
        }
    }
}

extension KeyTile {
    /// Muda a ação e, enquanto o utilizador não lhes mexer, o título e o ícone acompanham-na.
    mutating func setAction(_ new: DeckAction, pages: [Page]) {
        let old = action.suggestedTitle(pages: pages), next = new.suggestedTitle(pages: pages)
        // Os nomes do painel inicial também são automáticos, mas ficam enquanto a tecla fizer o mesmo.
        let isStarter = next != old && DeckStore.isStarterTitle(title)
        if title.isEmpty || title == old || isStarter { title = next }
        // A sequência do painel inicial é a única tecla com um ícone diferente do sugerido.
        if icon == action.suggestedIcon(pages: pages) || isStarter && ActionKind(action) == .sequence { icon = new.suggestedIcon(pages: pages) }
        action = new
    }
}

extension MediaCommand {
    var title: String {
        switch self {
        case .playPause: loc("Play/Pause")
        case .next: loc("Next Track")
        case .previous: loc("Previous Track")
        }
    }
    var symbol: String {
        switch self {
        case .playPause: "playpause.fill"
        case .next: "forward.fill"
        case .previous: "backward.fill"
        }
    }
}

extension VolumeCommand {
    var title: String {
        switch self {
        case .up: loc("Volume Up")
        case .down: loc("Volume Down")
        case .toggleMute: loc("Mute")
        case .set(let level): loc("Volume \(level.formatted(.percent.precision(.fractionLength(0))))")
        }
    }
    var symbol: String {
        switch self {
        case .up: "speaker.wave.3"
        case .down: "speaker.wave.1"
        case .toggleMute: "speaker.slash"
        case .set: "speaker.wave.2"
        }
    }
}

/// Avalia uma ligação enquanto se escreve, com as mesmas regras que o Mac aplica ao abri-la.
enum LinkCheck: Equatable {
    case empty, ready, needsConfirmation, invalid, forbidden

    private static let forbiddenSchemes: Set = ["file", "javascript", "data", "vbscript", "applescript", "blob", "about", "view-source"]

    init(_ text: String) {
        guard !text.isEmpty else { self = .empty; return }
        guard text.utf8.count <= 8_192, let url = URL(string: text), let scheme = url.scheme?.lowercased() else { self = .invalid; return }
        self = switch scheme {
        case _ where Self.forbiddenSchemes.contains(scheme): .forbidden
        case "http", "https": url.host()?.isEmpty == false ? .ready : .invalid
        case "mailto": .ready
        default: .needsConfirmation
        }
    }

    /// "exemplo.pt/a b" -> "https://exemplo.pt/a%20b". Não altera o que já traz esquema.
    static func normalised(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.wholeMatch(of: /[A-Za-z][A-Za-z0-9+.\-]*:[^0-9].*/) == nil else { return text }
        let full = "https://" + text
        return URL(string: full)?.absoluteString ?? full
    }

    var problem: String? {
        switch self {
        case .empty: loc("Type a web address.")
        case .invalid: loc("This is not a valid address.")
        case .forbidden: loc("Links of this type cannot be opened, for safety.")
        case .ready, .needsConfirmation: nil
        }
    }
}
