import CoreTransferable
import PainelModel
import PainelThemes
import SwiftUI
import UniformTypeIdentifiers

/// Nomes traduzidos das escolhas de um tema: "shape.arco", "material.areia"...
protocol ThemeOption: CaseIterable, Hashable, RawRepresentable, Sendable where RawValue == String, AllCases == [Self] {
    static var group: String { get }
}

extension ThemeOption {
    var title: String { Bundle.module.localizedString(forKey: "\(Self.group).\(rawValue)", value: rawValue, table: nil) }
}

extension KeyShape: ThemeOption { static var group: String { "shape" } }
extension SurfaceMaterial: ThemeOption { static var group: String { "material" } }
extension BackgroundPattern: ThemeOption { static var group: String { "pattern" } }
extension BorderStyle: ThemeOption { static var group: String { "border" } }
extension DepthStyle: ThemeOption { static var group: String { "depth" } }
extension TypeStyle: ThemeOption { static var group: String { "type" } }
extension PressMotion: ThemeOption { static var group: String { "motion" } }
extension KeySound: ThemeOption { static var group: String { "sound" } }
extension HapticStyle: ThemeOption { static var group: String { "haptic" } }

extension Theme {
    /// O tema pronto a desenhar, sem passar por uma seleção guardada.
    func resolved(_ overrides: ThemeOverrides = .init(), increasedContrast: Bool) -> ResolvedTheme {
        let custom = CustomTheme(theme: self, stamp: Stamp(counter: 0, device: DeviceID()))
        return resolveTheme(ThemeSelection(themeID: custom.id.uuidString, overrides: overrides), custom: [custom], scheme: .light, increasedContrast: increasedContrast)
    }

    /// Cópia editável, com nome e identificador próprios. O tema parceiro só se mantém se for um dos incluídos.
    func copy(named name: String, stamp: Stamp) -> CustomTheme {
        let id = UUID()
        var theme = self
        theme.id = id.uuidString
        theme.name = name
        theme.family = ""
        theme.partnerID = partnerID.flatMap { ThemeCatalog.shared.theme(id: $0) }?.id
        return CustomTheme(id: id, theme: theme, stamp: stamp)
    }
}

extension ThemeSelection {
    /// Escolhe um tema de modo a ser esse que aparece: se é do carácter oposto ao do sistema, deixa de o acompanhar.
    mutating func choose(_ theme: Theme, id: String, in scheme: ColorScheme) {
        if id != themeID { // o tema fica como na galeria; o espaço, o som e a vibração ligados são do painel, não do tema
            overrides.accent = nil; overrides.shape = nil; overrides.type = nil; overrides.motion = nil; overrides.sound = nil
        }
        themeID = id
        if theme.character != (scheme == .dark ? .escuro : .claro) { followsSystem = false }
    }
}

// MARK: Contraste

/// Cada cor da paleta, com o seu nome e onde é usada.
enum PaletteRole: String, CaseIterable, Identifiable {
    case background, background2, textOnBackground, key, key2, text, text2, accent, onAccent, border
    var id: Self { self }

    var keyPath: WritableKeyPath<ThemePalette, String> {
        switch self {
        case .background: \.background
        case .background2: \.background2
        case .textOnBackground: \.textOnBackground
        case .key: \.key
        case .key2: \.key2
        case .text: \.text
        case .text2: \.text2
        case .accent: \.accent
        case .onAccent: \.onAccent
        case .border: \.border
        }
    }

    var title: String {
        switch self {
        case .background: loc("Background")
        case .background2: loc("Background Detail")
        case .textOnBackground: loc("Text on Background")
        case .key: loc("Key")
        case .key2: loc("Key Shading")
        case .text: loc("Text")
        case .text2: loc("Secondary Text")
        case .accent: loc("Accent and Icons")
        case .onAccent: loc("Text on Accent")
        case .border: loc("Outline")
        }
    }

    static let backgroundRoles: [PaletteRole] = [.background, .background2, .textOnBackground]
    static let keyRoles: [PaletteRole] = [.key, .key2, .text, .text2, .accent, .onAccent, .border]

    /// Superfícies sobre as quais esta cor tem de se ver, e o contraste mínimo.
    fileprivate var surfaces: (against: [PaletteRole], minimum: Double)? {
        switch self {
        case .textOnBackground: ([.background, .background2], 4.5)
        case .text, .text2, .accent: ([.key, .key2], 4.5)
        case .onAccent: ([.accent], 4.5)
        case .border: ([.background, .background2], 3)
        case .background, .background2, .key, .key2: nil
        }
    }
}

/// Uma cor que o painel não vai usar tal como foi escolhida, por não se ler.
struct PaletteIssue: Identifiable, Equatable {
    let role: PaletteRole
    let chosen: String
    let corrected: String
    /// Pior contraste com as superfícies onde é usada; `nil` nas próprias superfícies.
    let ratio: Double?
    let minimum: Double
    var id: PaletteRole { role }

    var message: String {
        guard let ratio else { return loc("Too far from the main color: no text can be read on both.") }
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1)).rounded(rule: .down)
        return loc("Contrast \(ratio.formatted(style)):1. It needs \(minimum.formatted(style)):1.")
    }
}

extension ThemePalette {
    /// Compara com a paleta que o painel realmente desenha, por isso nunca diverge do que se vê.
    var issues: [PaletteIssue] {
        let fixed = corrected()
        return PaletteRole.allCases.compactMap { role in
            let chosen = self[keyPath: role.keyPath], better = fixed[keyPath: role.keyPath]
            guard chosen.caseInsensitiveCompare(better) != .orderedSame else { return nil }
            let ratio = role.surfaces?.against.compactMap { contrastRatio(chosen, self[keyPath: $0.keyPath]) }.min()
            return PaletteIssue(role: role, chosen: chosen, corrected: better, ratio: ratio, minimum: role.surfaces?.minimum ?? 4.5)
        }
    }
}

// MARK: Partilha

enum ThemeFileError: LocalizedError {
    case notATheme, newerVersion
    var errorDescription: String? {
        switch self {
        case .notATheme: loc("This file is not a theme, or it is damaged.")
        case .newerVersion: loc("This theme was made with a newer version of the app. Update the app and try again.")
        }
    }
}

/// Um tema num ficheiro, para partilhar com outra pessoa.
struct ThemeFile: Codable, Transferable {
    private static let format = "pt.cooptec.painel.theme"
    private static let version = 1
    private static let maxSize = 100_000

    private struct Header: Decodable { let format: String; let version: Int }

    private var format = ThemeFile.format
    private var version = ThemeFile.version
    private(set) var theme: Theme

    init(theme: Theme) { self.theme = theme }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try $0.encoded() }
            .suggestedFileName { $0.fileName }
    }

    var fileName: String {
        let name = theme.name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
        return (name.isEmpty ? loc("Theme") : String(name.prefix(60))) + ".json"
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// O ficheiro pode vir de qualquer lado: limita o tamanho, confirma o formato e corrige cores ilegíveis ou inválidas.
    static func decode(_ data: Data) throws -> Theme {
        let decoder = JSONDecoder()
        guard data.count <= maxSize, let header = try? decoder.decode(Header.self, from: data), header.format == format else { throw ThemeFileError.notATheme }
        guard header.version <= version else { throw ThemeFileError.newerVersion }
        guard var theme = try? decoder.decode(ThemeFile.self, from: data).theme else { throw ThemeFileError.notATheme }
        theme.name = String(theme.name.prefix(60))
        theme.palette = theme.palette.corrected()
        return theme
    }
}
