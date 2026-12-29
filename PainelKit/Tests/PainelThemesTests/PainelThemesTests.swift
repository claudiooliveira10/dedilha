import Foundation
import PainelModel
import SwiftUI
import Testing
@testable import PainelThemes

private let catalog = ThemeCatalog.shared

private func resolved(_ t: Theme, _ o: ThemeOverrides = .init(), strong: Bool = false) -> ResolvedTheme {
    ResolvedTheme(theme: t, overrides: o, increasedContrast: strong)
}

/// Todo o conteúdo de uma superfície lê-se sobre tudo o que a textura pode desenhar.
private func expectLegible(_ c: KeyColors, _ label: String) {
    for (name, ink) in [("text", c.text), ("text2", c.text2), ("accent", c.accent), ("ok", c.ok), ("warning", c.warning), ("error", c.error)] {
        for (a, b) in [(c.lo, c.hi), (c.fill, c.fill2)] {
            #expect(ink.worstContrast(over: a, b) >= 4.49, "\(label): \(name)")
        }
    }
    #expect(c.onAccent.contrast(with: c.accent) >= 4.49, "\(label): onAccent")
}

@Suite struct CatalogTests {
    @Test func ninetyThemesInFifteenFamiliesOfSix() {
        #expect(catalog.themes.count == 90)
        #expect(Set(catalog.themes.map(\.name)).count == 90)
        #expect(catalog.families.count == 15)
        for f in catalog.families { #expect(catalog.themes(in: f).count == 6) }
        #expect(catalog.theme(id: ThemeCatalog.defaultThemeID) != nil)
    }

    @Test func partnersAreMutualAndOpposite() throws {
        for t in catalog.themes {
            let partner = try #require(t.partnerID.flatMap(catalog.theme(id:)), "\(t.id)")
            #expect(partner.partnerID == t.id)
            #expect(partner.character != t.character)
        }
    }

    @Test func everyPairDiffersInStructureNotOnlyColour() {
        func traits(_ t: Theme) -> [String] {
            [t.shape.rawValue, t.material.rawValue, t.pattern.rawValue, t.border.rawValue, t.depth.rawValue,
             t.type.rawValue, t.motion.rawValue, t.sound.rawValue, t.haptic.rawValue, t.widgetFace.rawValue]
        }
        for (i, a) in catalog.themes.enumerated() {
            for b in catalog.themes[(i + 1)...] {
                #expect(zip(traits(a), traits(b)).filter { $0 != $1 }.count >= 6, "\(a.id) / \(b.id)")
                #expect((a.shape, a.material) != (b.shape, b.material), "\(a.id) / \(b.id)")
            }
        }
    }

    @Test func everyOptionIsUsedByATheme() {
        let t = catalog.themes
        #expect(Set(t.map(\.shape)).count == KeyShape.allCases.count)
        #expect(Set(t.map(\.material)).count == SurfaceMaterial.allCases.count)
        #expect(Set(t.map(\.pattern)).count == BackgroundPattern.allCases.count)
        #expect(Set(t.map(\.border)).count == BorderStyle.allCases.count)
        #expect(Set(t.map(\.motion)).count == PressMotion.allCases.count)
    }

    @Test func stringsAreTranslatedInBothLanguages() throws {
        let source = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/PainelThemes/Resources/Localizable.xcstrings")
        let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: source)) as? [String: Any])
        let strings = try #require(json["strings"] as? [String: [String: Any]])
        for key in catalog.themes.map({ "theme.\($0.id)" }) + catalog.families.flatMap({ ["family.\($0.id)", "family.idea.\($0.id)"] }) {
            let languages = try #require(strings[key]?["localizations"] as? [String: Any], "\(key)")
            #expect(Set(languages.keys) == ["en", "pt-PT"], "\(key)")
        }
    }
}

@Suite struct ContrastTests {
    @Test func formulaMatchesKnownValues() throws {
        #expect(abs(try #require(contrastRatio("#000000", "#FFFFFF")) - 21) < 0.001)
        #expect(abs(try #require(contrastRatio("#767676", "#FFFFFF")) - 4.54) < 0.01)
        #expect(contrastRatio("#12", "#FFFFFF") == nil)
        #expect(contrastRatio("#+12345", "#FFFFFF") == nil)
    }

    @Test func oklabRoundTripKeepsColour() throws {
        for t in catalog.themes {
            #expect(try #require(RGB(hex: t.palette.accent)).lightened(by: 0).hex == t.palette.accent)
        }
    }

    @Test(arguments: [false, true]) func everyThemeIsLegibleInEveryState(strong: Bool) {
        for t in catalog.themes {
            let r = resolved(t, strong: strong)
            #expect(r.theme.palette == t.palette, "\(t.id): paleta incluída não devia precisar de correção")
            for (state, c) in [("repouso", r.base), ("ligada", r.on), ("pintada", r.colors(tint: "#8A5CF6", isOn: false))] {
                expectLegible(c, "\(t.id) \(state)")
                expectLegible(c.inverted, "\(t.id) \(state) invertida")
                expectLegible(c.lit, "\(t.id) \(state) acesa")
            }
            let text = RGB(hex: t.palette.textOnBackground)!
            for (a, b) in [(r.bg, r.bg2), (r.bg2, r.motif), (r.bg, r.motif)] { #expect(text.worstContrast(over: a, b) >= 4.49, "\(t.id): fundo") }
        }
    }

    @Test func invertedKeysPaintAllContentInTheKeyColour() {
        for t in catalog.themes {
            let c = resolved(t).base, i = c.inverted
            #expect([i.text, i.text2, i.accent, i.ok, i.warning, i.error].allSatisfy { $0 == c.fill })
            #expect(i.fill == c.text && i.lo == c.text && i.hi == c.text)
        }
    }

    @Test func increasedContrastOutlineStandsOutFromKeyAndBackground() {
        var weak: [String] = []
        for t in catalog.themes {
            let r = resolved(t, strong: true)
            #expect(r.base.border == r.base.innerLine, "\(t.id): em repouso basta uma linha")
            for c in [r.base, r.on, r.colors(tint: "#FFFFFF", isOn: false), r.colors(tint: "#000000", isOn: false)] {
                #expect(c.border.worstContrast(over: r.bg, r.bg2) >= 2.99, "\(t.id)")
                #expect(c.innerLine.worstContrast(over: c.fill, c.fill2) >= 2.99, "\(t.id)")
                #expect(c.text2 == c.text)
            }
            if r.base.border.contrast(with: r.motif) < 2.99 { weak.append(t.id) }
        }
        #expect(weak == [], "contorno fraco sobre o desenho do fundo")
    }

    @Test func anyCustomAccentBecomesLegible() {
        let picks = ["#FFFFFF", "#000000", "#FFFF00", "#0000FF", "#FF0000", "#00FF00", "#808080", "#FFC0CB"]
        for t in catalog.themes {
            for hex in picks {
                var o = ThemeOverrides(); o.accent = hex
                let r = resolved(t, o)
                expectLegible(r.base, "\(t.id) acento \(hex)")
                expectLegible(r.on, "\(t.id) acento \(hex) ligada")
            }
        }
    }

    @Test func anyKeyTintIsLegible() {
        let r = resolved(catalog.themes[0])
        for v in stride(from: 0, through: 255, by: 15) {
            for hex in [String(format: "#%02X%02X%02X", v, v, v), String(format: "#%02X40%02X", v, 255 - v)] {
                expectLegible(r.colors(tint: hex, isOn: false), "cor \(hex)")
            }
        }
        #expect(r.colors(tint: "inválida", isOn: false) == r.base)
    }

    @Test func illegibleCustomPaletteIsRepaired() {
        var t = catalog.themes[0]
        t.palette.background = "#808080"; t.palette.background2 = "#FFFFFF"; t.palette.key = "#FFFFFF"; t.palette.key2 = "#000000"
        t.palette.text = "#EEEEEE"; t.palette.accent = "#FFFF00"; t.palette.textOnBackground = "não é cor"
        let r = resolved(t)
        expectLegible(r.base, "reparada")
        #expect(RGB(hex: r.theme.palette.textOnBackground)!.worstContrast(over: r.bg, r.bg2) >= 4.49)
        #expect(r.theme.palette.key == "#FFFFFF")
    }
}

@Suite struct ResolutionTests {
    @Test func followsSystemThroughThePartner() {
        let fixed = ThemeSelection(themeID: "azulejo"), follows = ThemeSelection(themeID: "azulejo", followsSystem: true)
        #expect(resolveTheme(fixed, custom: [], scheme: .dark, increasedContrast: false).theme.id == "azulejo")
        #expect(resolveTheme(follows, custom: [], scheme: .light, increasedContrast: false).theme.id == "azulejo")
        #expect(resolveTheme(follows, custom: [], scheme: .dark, increasedContrast: false).theme.id == "traineira")
    }

    @Test func customThemesResolveAndMissingOnesFallBack() {
        var theme = catalog.themes[3]
        theme.id = "meu"; theme.name = "Meu"
        let c = CustomTheme(theme: theme, stamp: Stamp(counter: 1, device: UUID()))
        let s = ThemeSelection(themeID: c.id.uuidString)
        #expect(resolveTheme(s, custom: [c], scheme: .light, increasedContrast: false).theme.id == "meu")
        #expect(theme.displayName == "Meu")
        #expect(resolveTheme(s, custom: [], scheme: .light, increasedContrast: false).theme.id == ThemeCatalog.defaultThemeID)
    }

    @Test func overridesReplaceThemeChoices() {
        var o = ThemeOverrides()
        o.shape = .onda; o.type = .mono; o.motion = .salta; o.sound = .sino; o.spacing = 9
        let r = resolved(catalog.themes[0], o)
        #expect(r.theme.shape == .onda && r.theme.type == .mono && r.theme.motion == .salta && r.theme.sound == .sino)
        #expect(r.spacing == 28)
    }
}

@Suite struct ShapeTests {
    @Test func contentStaysInsideEveryShape() {
        for shape in KeyShape.allCases {
            for isWidget in [false, true] {
                for size in [CGSize(width: 90, height: 90), CGSize(width: 190, height: 160), CGSize(width: 120, height: 170), CGSize(width: 400, height: 180)] {
                    let s = TileShape(shape, isWidget: isWidget), box = CGRect(origin: .zero, size: size), path = s.path(in: box), i = s.contentInsets(in: size)
                    let name = "\(shape) widget=\(isWidget) \(size)"
                    #expect(box.insetBy(dx: -0.6, dy: -0.6).contains(path.boundingRect), "\(name): sai da célula")
                    let safe = CGRect(x: i.leading, y: i.top, width: size.width - i.leading - i.trailing, height: size.height - i.top - i.bottom)
                    #expect(safe.width >= size.width * 0.5 && safe.height >= size.height * 0.4, "\(name): margem a mais")
                    // Os cantos exatos podem tocar a curva; o que importa é a zona onde o texto cai.
                    let r = safe.insetBy(dx: safe.width * 0.07, dy: safe.height * 0.07)
                    for p in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)] {
                        #expect(path.contains(p), "\(name): conteúdo fora da forma")
                    }
                }
            }
        }
    }

    /// Parte da altura livre que `KeyView` dá ao ícone de uma app com título.
    private func iconShare(_ s: KeyShape) -> CGFloat { s == .capsula || s == .circulo ? 0.62 : 0.56 }

    @Test func appIconsTakeAtLeastTwoFifthsOfTheCell() {
        let cell = CGSize(width: 180, height: 180)
        for t in catalog.themes {
            let face = TileMetrics(t.depth, size: cell).face(in: cell), i = TileShape(t.shape).contentInsets(in: face.size)
            let width = face.width - i.leading - i.trailing, height = face.height - i.top - i.bottom
            #expect(min(height * iconShare(t.shape), width * 0.66) >= cell.width * 0.4, "\(t.id) (\(t.shape))")
        }
    }

    @Test func statusBadgeStaysInsideEveryShape() {
        for shape in KeyShape.allCases {
            for size in [CGSize(width: 84, height: 84), CGSize(width: 180, height: 180), CGSize(width: 170, height: 150), CGSize(width: 120, height: 180), CGSize(width: 374, height: 180), CGSize(width: 180, height: 374)] {
                let s = TileShape(shape), path = s.path(in: CGRect(origin: .zero, size: size)), margin = min(size.width, size.height) * 0.1
                let c = s.badgeCenter(in: size, margin: margin)
                for step in 0..<16 {
                    let a = (Double(step) + 0.3) * .pi / 8
                    #expect(path.contains(CGPoint(x: c.x + cos(a) * margin * 0.95, y: c.y + sin(a) * margin * 0.95)), "\(shape) \(size)")
                }
            }
        }
    }

    /// Os quatro cantos do conteúdo de um widget ficam para dentro da costura ou da linha interior do tema.
    @Test func widgetContentClearsTheInnerLine() {
        for t in catalog.themes where t.innerLine > 0 {
            for size in [CGSize(width: 180, height: 180), CGSize(width: 374, height: 180), CGSize(width: 374, height: 374)] {
                let s = TileShape(t.shape, isWidget: true), metrics = TileMetrics(t.depth, size: size), face = metrics.face(in: size), line = t.innerLine * metrics.unit
                let i = s.contentInsets(in: face.size, line: line), inner = s.path(in: face.insetBy(dx: line, dy: line))
                for p in [CGPoint(x: i.leading, y: i.top), CGPoint(x: face.width - i.trailing, y: i.top),
                          CGPoint(x: i.leading, y: face.height - i.bottom), CGPoint(x: face.width - i.trailing, y: face.height - i.bottom)] {
                    #expect(inner.contains(p), "\(t.id) \(size) \(p)")
                }
            }
        }
    }

    @Test func ticketNotchesStayClearOfWidgetContent() {
        for size in [CGSize(width: 180, height: 180), CGSize(width: 374, height: 180), CGSize(width: 374, height: 374)] {
            let s = TileShape(.bilhete, isWidget: true), i = s.contentInsets(in: size), path = s.path(in: CGRect(origin: .zero, size: size))
            #expect(path.contains(CGPoint(x: i.leading - 5, y: size.height / 2)) && path.contains(CGPoint(x: size.width - i.trailing + 5, y: size.height / 2)))
        }
    }

    @Test func shapesAreDistinctSilhouettes() {
        let box = CGRect(x: 0, y: 0, width: 100, height: 100)
        func mask(_ s: KeyShape) -> [Bool] {
            let p = TileShape(s).path(in: box)
            return (0..<2500).map { p.contains(CGPoint(x: Double($0 % 50) * 2 + 1, y: Double($0 / 50) * 2 + 1)) }
        }
        let masks = KeyShape.allCases.map(mask)
        for i in masks.indices { for j in masks.indices where j > i {
            #expect(zip(masks[i], masks[j]).filter { $0 != $1 }.count >= 15, "\(KeyShape.allCases[i]) / \(KeyShape.allCases[j])")
        } }
    }
}

@Suite struct SoundTests {
    @Test func soundsAreCleanAndDistinct() {
        var seen: [[Float]] = []
        for sound in KeySound.allCases where sound != .mudo {
            let s = SoundSynth.samples(sound)
            #expect(s.count > 1000 && Double(s.count) / SoundSynth.sampleRate <= 0.5, "\(sound)")
            #expect(s.allSatisfy(\.isFinite) && s.map(abs).max()! <= 0.51 && s.map(abs).max()! > 0.2, "\(sound)")
            #expect(abs(s.first!) < 0.01 && abs(s.last!) < 0.01, "\(sound): estalido")
            #expect(!seen.contains(s))
            seen.append(s)
        }
        #expect(SoundSynth.samples(.mudo).isEmpty)
    }

    @Test func pitchedSoundsHaveTheRightFrequency() {
        for (sound, f) in [(KeySound.sino, 880.0), (.ceramica, 1450), (.madeira, 420)] {
            let s = SoundSynth.samples(sound)
            func power(_ f: Double) -> Double {
                let w = 2 * .pi * f / SoundSynth.sampleRate
                let (c, d) = s.enumerated().reduce((0.0, 0.0)) { ($0.0 + Double($1.element) * cos(w * Double($1.offset)), $0.1 + Double($1.element) * sin(w * Double($1.offset))) }
                return hypot(c, d)
            }
            #expect(power(f) > power(f * 1.35) * 3 && power(f) > power(f * 0.7) * 3, "\(sound)")
        }
    }
}
