import Foundation
import PainelPanel

/// Símbolos SF escolhidos para teclas, com pesquisa em português e inglês. Os que o sistema não tem ficam de fora;
/// nenhum é dos que a Apple reserva para os seus produtos.
struct SymbolLibrary: Decodable, Sendable {
    struct Category: Decodable, Sendable, Identifiable {
        let id: String
        let symbols: [String]
        var title: String { Bundle.module.localizedString(forKey: "symbols.\(id)", value: id, table: nil) }
    }

    private(set) var categories: [Category]
    /// Palavra comum, sem acentos -> inícios de partes do nome do símbolo.
    let terms: [String: [String]]
    /// Nomes em português dos símbolos, e o que cada final acrescenta: "bell.slash" é "Sino" com "com traço".
    private let names: [String: String], variants: [String: String]

    static let shared: SymbolLibrary = {
        guard let url = Bundle.module.url(forResource: "symbols", withExtension: "json"), let data = try? Data(contentsOf: url),
              var library = try? JSONDecoder().decode(SymbolLibrary.self, from: data)
        else { preconditionFailure("symbols.json em falta ou inválido no pacote") }
        library.categories = library.categories.map { Category(id: $0.id, symbols: $0.symbols.filter { TileIconView.available($0) == $0 }) }
        return library
    }()

    /// Nome para o VoiceOver e para as ajudas.
    func name(of symbol: String, portuguese: Bool = Bundle.module.preferredLocalizations.first?.hasPrefix("pt") == true) -> String {
        portuguese ? portugueseName(of: symbol[...]) ?? symbol.replacing(".", with: " ") : symbol.replacing(".", with: " ")
    }

    private func portugueseName(of symbol: Substring) -> String? {
        if let name = names[String(symbol)] { return name }
        for dot in symbol.indices where symbol[dot] == "." {
            if let variant = variants[String(symbol[symbol.index(after: dot)...])], let base = portugueseName(of: symbol[..<dot]) { return "\(base), \(variant)" }
        }
        return nil
    }

    /// Cada palavra tem de corresponder a um termo conhecido ou ao início de uma parte do nome.
    /// Com um termo completo ("carro"), o nome só conta por inteiro, para não aparecer "carrot".
    func search(_ query: String) -> [Category] {
        let words = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split(whereSeparator: { $0 == " " || $0 == "." })
        guard !words.isEmpty else { return categories }
        let options = words.map(String.init).map { word in terms[word].map { $0 + [word + "."] } ?? [word] + terms.filter { $0.key.hasPrefix(word) }.values.joined() }
        return categories.compactMap { category in
            let found = category.symbols.filter { name in
                options.allSatisfy { tokens in tokens.contains { ".\(name).".contains(".\($0)") } }
            }
            return found.isEmpty ? nil : Category(id: category.id, symbols: found)
        }
    }
}

enum EmojiLibrary {
    static let groups: [(id: String, emoji: [String])] = [
        ("faces", split("😀 😄 😁 😂 🙂 😉 😊 😍 😎 🤓 🤔 🤫 😴 🥳 🤯 😱 😡 🤖 👻 👽 💩 👋 👍 👎 👏 🙌 🙏 💪 👀 🧠 ❤️ 🧡 💛 💚 💙 💜 🖤 🤍 💯 🔥 ✨ ⭐️ ⚡️ 💥")),
        ("work", split("💼 📁 📂 🗂️ 📄 📝 📌 📎 ✂️ 📐 📏 🖊️ 🖌️ 📚 📖 📰 📅 📈 📉 📊 💡 🔍 🔒 🔓 🔑 🛠️ 🔧 🔨 ⚙️ 🧪 🧲 📦 📬 📧 📨 📞 💬 📣 🔔 🔕 ✅ ❌ ❓ ❗️ ⚠️ 🚫 🎯 🏆 🎓 💰 💶 💳 🧾 🛒")),
        ("media", split("💻 🖥️ ⌨️ 🖱️ 🖨️ 📱 🎧 🎤 🎵 🎶 🎸 🎹 🥁 🎻 🎺 🎬 🎥 📷 📸 📺 📻 🔊 🔇 🎮 🕹️ 🎲 🧩 🎨 🎭 🎟️ ⏰ ⏱️ ⏳ 🔋 🔌 📡 🛰️ 🚀")),
        ("life", split("🏠 🏡 🏢 🛋️ 🛏️ 🚿 🧹 🧺 ☕️ 🍵 🥤 🍺 🍷 🍽️ 🍳 🥐 🍞 🧀 🍎 🍌 🍊 🍓 🥑 🥕 🍕 🍔 🍟 🍣 🍪 🎂 🍫 🍦 👕 👟 👓 🎒 ☂️ 🎁 🎈 🎉 🕯️ 💊 🩺")),
        ("nature", split("☀️ 🌤️ ☁️ 🌧️ ⛈️ ❄️ 🌈 🌙 🌍 🌊 🏔️ 🏖️ 🌲 🌳 🌵 🌿 🍀 🍁 🌸 🌻 🌹 🐶 🐱 🐭 🐰 🦊 🐻 🐼 🐨 🦁 🐸 🐵 🐔 🐧 🦉 🐝 🦋 🐢 🐟 🐬 🐙")),
        ("travel", split("🚗 🚕 🚌 🚆 🚇 🚲 🛵 ✈️ ⛵️ ⚓️ 🗺️ 🧭 🧳 📍 🏁 🚩 ⚽️ 🏀 🏈 🎾 🏐 🏓 🏸 🥊 🧘 🏃 🚴 🏊 🏄 ⛷️ 🏋️ 🇵🇹 🇪🇺 🇬🇧 🇺🇸 🇧🇷 🇪🇸 🇫🇷 🇩🇪 🇮🇹")),
    ]

    static func title(_ id: String) -> String { Bundle.module.localizedString(forKey: "emoji.\(id)", value: id, table: nil) }

    /// Último emoji de um texto escrito ou colado.
    static func emoji(in text: String) -> String? { text.last(where: \.isEmoji).map(String.init) }

    private static func split(_ text: String) -> [String] { text.split(separator: " ").map(String.init) }
}

extension Character {
    /// Algarismos e "#" só contam como emoji quando trazem a sequência que os torna emoji.
    var isEmoji: Bool {
        guard let first = unicodeScalars.first, first.properties.isEmoji else { return false }
        return first.properties.isEmojiPresentation || unicodeScalars.count > 1
    }
}
