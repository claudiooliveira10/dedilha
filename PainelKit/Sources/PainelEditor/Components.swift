import PainelModel
import PainelPanel
import SwiftUI

/// Moldura das folhas do editor: título, botão de fecho e, no Mac, um tamanho confortável.
struct SheetFrame<Content: View>: View {
    let title: String
    var search: Binding<String> = .constant("")
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(loc("Done")) { dismiss() } } }
        }
        .closesWithEscape(clearing: search)
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 560, minHeight: 440, idealHeight: 600)
        #endif
    }
}

extension View {
    /// No Mac, Escape fecha a folha; com texto na pesquisa, começa por limpá-lo.
    func closesWithEscape(clearing search: Binding<String> = .constant("")) -> some View { modifier(EscapeCloses(search: search)) }
}

private struct EscapeCloses: ViewModifier {
    @Binding var search: String
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        #if os(macOS)
        // Um atalho, e não `onExitCommand`: o campo de pesquisa ficava com o primeiro Escape, mesmo vazio.
        content.background {
            Button(loc("Done")) { if search.isEmpty { dismiss() } else { search = "" } }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        #else
        content
        #endif
    }
}

/// Ícone de uma tecla ou página, dentro das listas do editor.
struct IconThumb: View {
    let icon: TileIcon
    let catalog: MacCatalog
    var side: CGFloat = 28

    var body: some View {
        TileIconView(icon: icon, assets: catalog.image).frame(width: side, height: side)
    }
}

/// Linha que abre uma escolha noutra folha.
struct ChoiceRow<Value: View>: View {
    let title: String
    /// O que está escolhido, para o VoiceOver.
    let spokenValue: String
    let action: () -> Void
    @ViewBuilder let value: Value

    var body: some View {
        HStack {
            Text(title).accessibilityHidden(true)
            Spacer()
            Button(action: action) {
                HStack(spacing: 6) {
                    value.lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            .accessibilityLabel(title)
            .accessibilityValue(spokenValue)
        }
    }
}

extension TileIcon {
    @MainActor func spokenName(_ catalog: MacCatalog) -> String {
        switch self {
        case .symbol(let name): SymbolLibrary.shared.name(of: name)
        case .emoji(let emoji): emoji
        case .app(let bundleID): catalog.apps.first { $0.bundleID == bundleID }?.name ?? loc("App")
        case .image: loc("Image")
        }
    }
}

/// Campo de uma linha com o nome sempre à vista; no iPad, um `TextField` preenchido não o mostra.
struct NameField: View {
    let title: String
    @Binding var text: String
    var prompt = ""

    var body: some View {
        #if os(macOS)
        TextField(title, text: $text, prompt: Text(prompt))
        #else
        HStack {
            Text(title).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(prompt)).multilineTextAlignment(.trailing)
        }
        #endif
    }
}

/// Aviso curto, com símbolo além da cor.
struct Notice: View {
    let text: String
    var symbol = "exclamationmark.triangle.fill"
    var color = Color.orange

    var body: some View {
        Label { Text(text).foregroundStyle(.primary) } icon: { Image(systemName: symbol).foregroundStyle(color) }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Cor

extension Color {
    init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(.sRGB, red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }

    /// "#RRGGBB" em sRGB; a transparência perde-se e cores fora de sRGB são aproximadas.
    var hex: String {
        let c = resolve(in: EnvironmentValues())
        let parts = [c.red, c.green, c.blue].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }
}

extension Binding<String> {
    var color: Binding<Color> {
        Binding<Color>(get: { Color(hex: wrappedValue) ?? .gray }, set: { new in if new.hex != wrappedValue { wrappedValue = new.hex } })
    }
}

/// Cor própria de uma tecla ou acento: a do tema, algumas sugestões ou qualquer outra.
struct TintPicker: View {
    let title: String
    @Binding var hex: String?

    private static let presets = ["#C62828", "#E8710A", "#F2B705", "#2E7D32", "#00838F", "#1565C0", "#6A3FC4", "#C2185B", "#5D4037", "#263238"]

    private static func name(_ index: Int) -> String {
        [loc("Red"), loc("Orange"), loc("Yellow"), loc("Green"), loc("Teal"), loc("Blue"), loc("Purple"), loc("Pink"), loc("Brown"), loc("Slate")][index]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ColorPicker(title, selection: Binding(get: { hex.flatMap(Color.init(hex:)) ?? .gray }, set: { new in if new.hex != hex { hex = new.hex } }), supportsOpacity: false)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 0)], alignment: .leading, spacing: 0) {
                swatch(nil, loc("Theme color"))
                ForEach(Self.presets.indices, id: \.self) { swatch(Self.presets[$0], Self.name($0)) }
            }
        }
    }

    private func swatch(_ value: String?, _ name: String) -> some View {
        Button { hex = value } label: {
            ZStack {
                if let value {
                    Circle().fill(Color(hex: value) ?? .gray).stroke(.separator, lineWidth: 1)
                } else {
                    Circle().strokeBorder(.secondary, lineWidth: 1.5)
                    Image(systemName: "paintpalette").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                if hex == value { Circle().strokeBorder(.tint, lineWidth: 3).padding(-4) }
            }
            .frame(width: 26, height: 26)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(hex == value ? .isSelected : [])
        .help(name)
    }
}
