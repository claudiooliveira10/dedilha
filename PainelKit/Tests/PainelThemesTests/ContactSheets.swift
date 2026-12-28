#if os(macOS)
import AppKit
import PainelModel
import SwiftUI
import Testing
@testable import PainelThemes

/// Folhas de contacto dos temas. Só correm com TEMAS_OUT=<pasta>:
/// `TEMAS_OUT=/tmp/temas swift test --filter ContactSheets`
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["TEMAS_OUT"] != nil)) struct ContactSheets {
    private let out = URL(filePath: ProcessInfo.processInfo.environment["TEMAS_OUT"] ?? "/dev/null")

    private func write(_ view: some View, _ name: String, scale: CGFloat = 1) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try png.write(to: out.appending(path: name))
    }

    private func sheet(strong: Bool, prefix: String, pressed: Bool = false) throws {
        for (i, family) in ThemeCatalog.shared.families.enumerated() {
            let themes = ThemeCatalog.shared.themes(in: family)
            let grid = Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(0..<2, id: \.self) { row in
                    GridRow { ForEach(themes[(row * 3)..<(row * 3 + 3)]) { SamplePanel(theme: ResolvedTheme(theme: $0, overrides: .init(), increasedContrast: strong), allPressed: pressed) } }
                }
            }
            try write(grid.padding(12).background(.gray), "\(prefix)-\(i)-\(family.id).png")
        }
    }

    @Test func families() throws { try sheet(strong: false, prefix: "normal") }
    @Test func increasedContrast() throws { try sheet(strong: true, prefix: "contraste") }
    @Test func pressed() throws { try sheet(strong: false, prefix: "premido", pressed: true) }

    /// Teclas pequenas, como numa janela estreita do Mac.
    @Test func small() throws {
        let view = LazyVGrid(columns: Array(repeating: GridItem(.fixed(230), spacing: 8), count: 8), spacing: 8) {
            ForEach(ThemeCatalog.shared.themes) { t in
                let theme = ResolvedTheme(theme: t, overrides: .init(), increasedContrast: false)
                HStack(spacing: theme.spacing) {
                    ForEach(["mail.fill", "star.fill"], id: \.self) { symbol in
                        KeyBody(label: VStack(spacing: 2) {
                            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(symbol == "star.fill" ? theme.on.accent.color : theme.ink.accent)
                            Text(verbatim: "Label").font(theme.font(.caption)).lineLimit(1).minimumScaleFactor(0.7)
                        }, isPressed: false, tint: nil, isOn: symbol == "star.fill", status: .normal)
                        .frame(width: 84, height: 84)
                    }
                }
                .frame(width: 230, height: 112).background { PanelBackground() }.clipped().environment(\.panelTheme, theme)
            }
        }
        try write(view.frame(width: 1900).background(.gray), "pequeno.png")
    }

    /// Todos em cinzento e pequenos: têm de se distinguir pela estrutura.
    @Test func greyscale() throws {
        let columns = Array(repeating: GridItem(.fixed(300), spacing: 8), count: 6)
        let view = LazyVGrid(columns: columns, spacing: 8) {
            ForEach(ThemeCatalog.shared.themes) { t in
                SamplePanel(theme: ResolvedTheme(theme: t, overrides: .init(), increasedContrast: false), allPressed: false)
                    .scaleEffect(0.5).frame(width: 300, height: 212)
            }
        }
        try write(view.frame(width: 1840).grayscale(1).background(.gray), "cinzento.png")
    }
}

private struct SamplePanel: View {
    let theme: ResolvedTheme
    let allPressed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing) {
            Text(theme.theme.displayName).font(theme.font(.headline)).modifier(PanelCaption())
            HStack(spacing: theme.spacing) {
                key("Safari", "safari"); key("Focus", "moon.fill", isOn: true); key("Play", "playpause.fill"); key("Export", "square.and.arrow.up", tint: "#7C3AED")
            }
            HStack(spacing: theme.spacing) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "10:24").font(theme.font(size: 42, isValue: true)).minimumScaleFactor(0.5)
                    Text(verbatim: "Monday, 28").font(theme.font(.footnote)).foregroundStyle(theme.ink.secondary)
                    Capsule().fill(.tertiary).frame(width: 90, height: 6)
                }
                .lineLimit(1)
                .modifier(TileSurface())
                key("Mute", "mic.slash.fill", status: .failed)
                key("Render", "film", pressed: true)
            }
        }
        .padding(20)
        .frame(width: 600, height: 424)
        .background { PanelBackground() }
        .clipped()
        .environment(\.panelTheme, theme)
    }

    private func key(_ title: String, _ symbol: String, isOn: Bool = false, tint: String? = nil, status: KeyStatus = .normal, pressed: Bool = false) -> some View {
        KeyBody(label: VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.tertiary).frame(height: 40)
            Text(title).lineLimit(1).minimumScaleFactor(0.7)
        }, isPressed: pressed || allPressed, tint: tint, isOn: isOn, status: status)
    }
}
#endif
