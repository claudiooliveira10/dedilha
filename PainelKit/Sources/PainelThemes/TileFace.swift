import SwiftUI
import PainelModel

/// Medidas de profundidade, em proporção com a tecla.
struct TileMetrics: Hashable {
    let depth: DepthStyle
    let unit: CGFloat
    static let margin: CGFloat = 44

    init(_ depth: DepthStyle, size: CGSize) { self.depth = depth; unit = (min(size.width, size.height) * 0.05).clamped(3, 8) }

    /// Área da face: a extrusão e a sombra dura ficam dentro da célula, sem invadir a tecla vizinha.
    func face(in size: CGSize) -> CGRect {
        var r = CGRect(origin: .zero, size: size)
        switch depth {
        case .extrusao: r.size.height -= unit * 1.3
        case .sombra_dura: r.size.width -= unit; r.size.height -= unit
        default: break
        }
        return r
    }

    /// Quanto a face desce ao premir `afunda`.
    var travel: CGSize {
        switch depth {
        case .extrusao: CGSize(width: 0, height: unit)
        case .sombra_dura: CGSize(width: unit * 0.8, height: unit * 0.8)
        case .rebaixo, .plano, .brilho_int: CGSize(width: 0, height: unit * 0.5)
        case .flutua, .sombra_suave: CGSize(width: 0, height: unit * 0.7)
        }
    }
}

/// O que está por trás da face: sombra, lateral ou halo. Não se mexe quando a tecla é premida.
struct TileBase: View, Equatable {
    let theme: ResolvedTheme
    let colors: KeyColors
    let isWidget: Bool

    nonisolated static func == (a: TileBase, b: TileBase) -> Bool { a.colors == b.colors && a.isWidget == b.isWidget && a.theme == b.theme }

    var body: some View {
        Canvas { ctx, full in
            let m = TileMetrics.margin
            let size = CGSize(width: full.width - m * 2, height: full.height - m * 2)
            guard size.width > 4, size.height > 4 else { return }
            ctx.translateBy(x: m, y: m)
            draw(ctx, size)
        }
        .padding(-TileMetrics.margin)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let t = theme.theme, metrics = TileMetrics(t.depth, size: size), u = metrics.unit
        let path = TileShape(t.shape, isWidget: isWidget).path(in: metrics.face(in: size))
        let dark = theme.bg.luminance < 0.18
        let shadow = theme.bg2.lightened(by: dark ? -0.3 : -0.42)
        func cast(y: CGFloat, blur: CGFloat, opacity: Double) {
            var layer = ctx
            layer.addFilter(.blur(radius: blur))
            layer.fill(path.offsetBy(dx: 0, dy: y), with: .color(shadow.color.opacity(opacity)))
        }
        switch t.depth {
        case .plano:
            if [.cantos, .nenhuma, .pesponto, .bisel, .base].contains(t.border) { cast(y: 1, blur: 2, opacity: dark ? 0.8 : 0.5) }
        case .brilho_int: cast(y: u * 0.4, blur: u, opacity: dark ? 0.7 : 0.4)
        case .rebaixo:
            // Aro de luz em baixo e sombra em cima: a tecla parece encaixada no painel.
            let light = theme.bg.lightened(by: dark ? 0.14 : 0.08)
            ctx.stroke(path.offsetBy(dx: 0, dy: 1.2), with: .color(light.color), lineWidth: 2)
            ctx.stroke(path.offsetBy(dx: 0, dy: -1), with: .color(shadow.color.opacity(dark ? 0.9 : 0.35)), lineWidth: 2)
        case .sombra_suave:
            cast(y: u * 0.8, blur: u * 1.3, opacity: dark ? 0.85 : 0.4)
            cast(y: 1, blur: 1.5, opacity: dark ? 0.6 : 0.3)
        case .flutua:
            cast(y: u * 2, blur: u * 2.4, opacity: dark ? 0.95 : 0.5)
            cast(y: u * 0.5, blur: u * 0.6, opacity: dark ? 0.5 : 0.2)
        case .sombra_dura:
            let hard = theme.base.border.mixed(dark ? .black : theme.base.text, 0.35)
            ctx.fill(sweep(path, dx: u, dy: u), with: .color(hard.color))
        case .extrusao:
            cast(y: u * 2, blur: u, opacity: dark ? 0.9 : 0.4)
            let sideColor = colors.fill2.lightened(by: colors.isDark ? -0.09 : -0.26)
            ctx.fill(sweep(path, dx: 0, dy: u * 1.3), with: .linearGradient(Gradient(colors: [sideColor.color, sideColor.lightened(by: -0.07).color]),
                startPoint: CGPoint(x: 0, y: size.height * 0.8), endPoint: CGPoint(x: 0, y: size.height)))
        }
        if t.border == .brilho {
            for (width, blur, opacity) in [(u * 1.4, u * 1.8, 0.55), (u * 0.6, u * 0.5, 0.7)] {
                var halo = ctx
                halo.addFilter(.blur(radius: blur))
                halo.stroke(path, with: .color(colors.glow.color.opacity(opacity)), lineWidth: width)
            }
        }
    }

    /// Volume deixado pela forma ao deslizar de (0, 0) até (dx, dy).
    private func sweep(_ path: Path, dx: CGFloat, dy: CGFloat) -> Path {
        let steps = max(2, Int(max(dx, dy).rounded(.up)) * 2)
        return Path { p in
            for i in 0...steps { p.addPath(path.offsetBy(dx: dx * CGFloat(i) / CGFloat(steps), dy: dy * CGFloat(i) / CGFloat(steps))) }
        }
    }
}

/// A face da tecla: material, luz interior e contorno. Desenhada uma vez; só volta a ser desenhada se mudar o tema, a cor ou o tamanho.
struct TileFace: View, Equatable {
    let theme: ResolvedTheme
    let colors: KeyColors
    let isWidget: Bool
    let seed: Int

    nonisolated static func == (a: TileFace, b: TileFace) -> Bool {
        a.colors == b.colors && a.isWidget == b.isWidget && a.seed == b.seed && a.theme == b.theme
    }

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 4, size.height > 4 else { return }
            draw(ctx, size)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let t = theme.theme, metrics = TileMetrics(t.depth, size: size), rect = metrics.face(in: size), u = metrics.unit
        let shape = TileShape(t.shape, isWidget: isWidget), path = shape.path(in: rect)
        var inside = ctx
        inside.clip(to: path)
        MaterialPainter(rect: path.boundingRect, colors: colors, isWidget: isWidget, seed: seed).paint(t.material, in: inside)
        light(inside, path, u)
        border(ctx, inside, shape, rect, path, u)
        // Aumentar Contraste reforça o contorno e mantém o tema: o iPad e o Mac continuam parecidos mesmo com definições diferentes.
        if theme.increasedContrast {
            if colors.innerLine != colors.border { inside.stroke(path, with: .color(colors.innerLine.color), lineWidth: 6) }
            inside.stroke(path, with: .color(colors.border.color), lineWidth: 3.6)
        }
    }

    private func light(_ inside: GraphicsContext, _ path: Path, _ u: CGFloat) {
        let c = colors
        switch theme.theme.depth {
        case .rebaixo:
            var layer = inside
            layer.addFilter(.blur(radius: u * 0.7))
            let shade = c.fill2.lightened(by: c.isDark ? -0.2 : -0.3)
            layer.stroke(path.offsetBy(dx: 0, dy: u * 0.35), with: .color(shade.color.opacity(c.isDark ? 0.95 : 0.6)), lineWidth: u * 1.1)
        case .brilho_int:
            var layer = inside
            layer.addFilter(.blur(radius: u * 1.1))
            layer.stroke(path, with: .color(c.glow.mixed(c.hi, 0.35).color.opacity(c.isDark ? 0.75 : 0.5)), lineWidth: u * 1.7)
        case .sombra_suave, .flutua, .extrusao:
            // Aresta superior iluminada.
            inside.stroke(path.offsetBy(dx: 0, dy: 1), with: .color(c.fill.lightened(by: 0.12).color.opacity(0.8)), lineWidth: 1.6)
        case .plano, .sombra_dura: break
        }
    }

    private func border(_ ctx: GraphicsContext, _ inside: GraphicsContext, _ shape: TileShape, _ rect: CGRect, _ path: Path, _ u: CGFloat) {
        let line = colors.border.color
        func inner(_ d: CGFloat) -> Path { shape.path(in: rect.insetBy(dx: d, dy: d)) }
        // O traço é centrado na aresta e recortado por dentro: metade da largura fica visível.
        switch theme.theme.border {
        case .nenhuma: break
        case .fina: inside.stroke(path, with: .color(line), lineWidth: 2.6)
        case .grossa: inside.stroke(path, with: .color(line), lineWidth: max(5, u * 1.1))
        case .dupla:
            inside.stroke(path, with: .color(line), lineWidth: 3.4)
            ctx.stroke(inner(u * BorderStyle.innerLine), with: .color(line.opacity(0.85)), lineWidth: 1)
        case .pesponto:
            let seam = inner(u * BorderStyle.seam)
            let style = StrokeStyle(lineWidth: max(1.4, u * 0.26), lineCap: .round, dash: [u * 1.05, u * 0.85])
            ctx.stroke(seam.offsetBy(dx: 0, dy: 1), with: .color(colors.lo.lightened(by: -0.08).color.opacity(0.7)), style: style)
            ctx.stroke(seam, with: .color(colors.accent.color.opacity(0.85)), style: style)
            inside.stroke(path, with: .color(line.opacity(0.6)), lineWidth: 1.6)
        case .bisel:
            let w = u * 0.5
            var lit = inside, shaded = inside
            lit.clip(to: path.offsetBy(dx: w, dy: w), options: .inverse)
            lit.fill(path, with: .color(colors.fill.lightened(by: colors.isDark ? 0.24 : 0.14).color))
            shaded.clip(to: path.offsetBy(dx: -w, dy: -w), options: .inverse)
            shaded.fill(path, with: .color(colors.fill2.lightened(by: colors.isDark ? -0.16 : -0.3).color))
        case .base:
            var foot = inside
            foot.clip(to: path.offsetBy(dx: 0, dy: -u * 0.85), options: .inverse)
            foot.fill(path, with: .color(colors.accent.color))
            inside.stroke(path, with: .color(line.opacity(0.7)), lineWidth: 1.6)
        case .cantos:
            let b = path.boundingRect.insetBy(dx: -1, dy: -1), arm = min(b.width, b.height) * 0.27
            var corners = ctx
            corners.clip(to: Path { p in
                for x in [b.minX, b.maxX - arm] { for y in [b.minY, b.maxY - arm] { p.addRect(CGRect(x: x, y: y, width: arm, height: arm)) } }
            })
            corners.clip(to: path)
            corners.stroke(path, with: .color(colors.accent.color), lineWidth: max(4, u * 0.8))
            inside.stroke(path, with: .color(line.opacity(0.45)), lineWidth: 1.4)
        case .brilho: inside.stroke(path, with: .color(colors.glow.color), lineWidth: 3.6)
        }
        if theme.theme.material == .contorno { ctx.stroke(inner(u * SurfaceMaterial.innerLine), with: .color(line.opacity(0.4)), lineWidth: 0.8) }
        if theme.theme.material == .tinta { roughEdge(ctx, inner(1.5), line) }
    }

    /// Segundo traço ligeiramente desencontrado, como desenhado à mão.
    private func roughEdge(_ ctx: GraphicsContext, _ path: Path, _ line: Color) {
        var rng = SeededRandom(seed + 77)
        let b = path.boundingRect
        for _ in 0..<2 {
            var layer = ctx
            layer.translateBy(x: b.midX, y: b.midY)
            layer.rotate(by: .degrees(rng.value(-0.9, 0.9)))
            layer.translateBy(x: -b.midX + rng.value(-1, 1), y: -b.midY + rng.value(-1, 1))
            layer.stroke(path, with: .color(line.opacity(0.7)), style: StrokeStyle(lineWidth: rng.value(0.8, 1.5), lineCap: .round, dash: [rng.value(50, 90), rng.value(2, 7)]))
        }
    }
}

private extension BorderStyle {
    static let innerLine: CGFloat = 0.95, seam: CGFloat = 1.15
}
private extension SurfaceMaterial {
    static let innerLine: CGFloat = 1.5
}

extension Theme {
    /// Distância da aresta à linha desenhada mais para dentro, em unidades de `TileMetrics`; 0 = nenhuma.
    var innerLine: CGFloat {
        if material == .contorno { return SurfaceMaterial.innerLine }
        return switch border { case .pesponto: BorderStyle.seam; case .dupla: BorderStyle.innerLine; default: 0 }
    }
}
