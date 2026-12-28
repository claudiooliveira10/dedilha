#if os(macOS)
import Foundation
import PainelModel

/// Os argumentos podem vir de outro aparelho ou de um painel importado: tudo se valida antes de usar.
enum Validation {
    static let maxSteps = 50
    static let maxDelay = 60.0
    static let maxText = 1_000_000

    enum URLDecision: Equatable { case open(URL), confirm(URL), reject }

    /// Esquemas que executam código ou chegam a ficheiros; nem com confirmação.
    private static let forbiddenSchemes: Set = ["file", "javascript", "data", "vbscript", "applescript", "blob", "about", "view-source"]

    static func url(_ text: String) -> URLDecision {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 8192, !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              let url = URL(string: text), let scheme = url.scheme?.lowercased(), !forbiddenSchemes.contains(scheme) else { return .reject }
        switch scheme {
        case "http", "https": return url.host()?.isEmpty == false ? .open(url) : .reject
        case "mailto": return .open(url)
        default: return .confirm(url)
        }
    }

    static func isBundleID(_ text: String) -> Bool { text.wholeMatch(of: /[A-Za-z0-9._\-]{1,255}/) != nil }

    static func isShortcutName(_ text: String) -> Bool { !text.isEmpty && text.count <= 255 && !text.contains("\0") }

    static func shortcutURL(name: String, input: String?) -> URL? {
        var parts = URLComponents()
        parts.scheme = "shortcuts"
        parts.host = "run-shortcut"
        parts.queryItems = [.init(name: "name", value: name)]
        if let input { parts.queryItems? += [.init(name: "input", value: "text"), .init(name: "text", value: input)] }
        // Sem isto, um "+" poderia ser lido como espaço.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacing("+", with: "%2B")
        return parts.url
    }

    static func stepCount(_ action: DeckAction) -> Int {
        guard case .sequence(let steps) = action else { return 1 }
        return steps.reduce(1) { $0 + stepCount($1.action) }
    }
}
#endif
