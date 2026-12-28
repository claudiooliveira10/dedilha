import SwiftUI
import PainelModel

/// Textura de uma superfície. Usa só cores entre `lo` e `hi`, sobre as quais o texto continua legível.
struct MaterialPainter {
    let rect: CGRect
    let colors: KeyColors
    let isWidget: Bool
    let seed: Int
    private var side: CGFloat { min(rect.width, rect.height) }

    /// Pinta a base e a textura; o contexto já vem recortado pela forma.
    func paint(_ material: SurfaceMaterial, in ctx: GraphicsContext) {
        let c = colors
        var rng = SeededRandom(seed)
        switch material {
        case .mate:
            vertical(ctx, [c.fill, c.fill2])
        case .esmalte:
            vertical(ctx, [c.fill, c.fill2, c.lo])
            gloss(ctx)
        case .metal: metal(ctx, &rng)
        case .tecido: weave(ctx)
        case .madeira: wood(ctx, &rng)
        case .pedra: stone(ctx, &rng)
        case .ceramica:
            radial(ctx, [c.hi, c.fill, c.fill2, c.lo], at: UnitPoint(x: 0.38, y: 0.3), reach: 0.95)
            var shine = ctx
            shine.addFilter(.blur(radius: side * 0.025))
            let o = CGRect(x: rect.minX + side * 0.14, y: rect.minY + side * 0.08, width: rect.width * 0.42, height: side * 0.15)
            shine.fill(Path(ellipseIn: o), with: .color(c.hi.color.opacity(0.9)))
        case .borracha:
            vertical(ctx, [c.fill, c.fill2])
            rim(ctx, c.lo, width: side * 0.16, blur: side * 0.05, opacity: 0.9)
            if !isWidget { grip(ctx) } // num widget passaria por trás dos botões
        case .couro: leather(ctx, &rng)
        case .cera:
            radial(ctx, [c.hi, c.fill, c.fill2], at: UnitPoint(x: 0.5, y: 0.6), reach: 0.7)
            rim(ctx, c.lo, width: side * 0.09, blur: side * 0.04, opacity: 0.7)
            var glow = ctx
            glow.addFilter(.blur(radius: side * 0.05))
            glow.fill(Path(ellipseIn: CGRect(x: rect.minX + rect.width * 0.12, y: rect.maxY - side * 0.2, width: rect.width * 0.76, height: side * 0.15)), with: .color(c.hi.color))
        case .areia: sand(ctx, &rng)
        case .gelo: ice(ctx, &rng)
        case .vidro: glass(ctx)
        case .contorno: ctx.fill(Path(rect), with: .color(c.fill.color))
        case .tinta: inkWash(ctx, &rng)
        case .veludo: velvet(ctx, &rng)
        }
    }

    // MARK: Bases

    private func vertical(_ ctx: GraphicsContext, _ stops: [RGB]) {
        ctx.fill(Path(rect), with: .linearGradient(Gradient(colors: stops.map(\.color)),
                                                  startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
    }

    private func diagonal(_ ctx: GraphicsContext, _ stops: [Gradient.Stop]) {
        ctx.fill(Path(rect), with: .linearGradient(Gradient(stops: stops), startPoint: rect.origin, endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
    }

    private func radial(_ ctx: GraphicsContext, _ stops: [RGB], at u: UnitPoint, reach: CGFloat) {
        let centre = CGPoint(x: rect.minX + rect.width * u.x, y: rect.minY + rect.height * u.y)
        ctx.fill(Path(rect), with: .radialGradient(Gradient(colors: stops.map(\.color)), center: centre, startRadius: 0,
                                                  endRadius: max(rect.width, rect.height) * reach))
    }

    private func rim(_ ctx: GraphicsContext, _ color: RGB, width: CGFloat, blur: CGFloat, opacity: Double) {
        var layer = ctx
        layer.addFilter(.blur(radius: blur))
        layer.stroke(Path(rect), with: .color(color.color.opacity(opacity)), lineWidth: width)
    }

    // MARK: Texturas

    /// Reflexo de esmalte: mancha clara de rebordo nítido no topo.
    private func gloss(_ ctx: GraphicsContext) {
        let r = rect.insetBy(dx: side * 0.06, dy: side * 0.05)
        let h = side * 0.36
        let path = Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + h * 0.55))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + h * 0.9), control: CGPoint(x: r.midX, y: r.minY + h * 1.25))
            p.closeSubpath()
        }
        ctx.fill(path, with: .linearGradient(Gradient(colors: [colors.hi.color, colors.hi.color.opacity(0.35)]),
                                            startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.minY + h)))
    }

    private func metal(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let c = colors
        diagonal(ctx, [.init(color: c.fill2.color, location: 0), .init(color: c.hi.color, location: 0.22), .init(color: c.fill.color, location: 0.4),
                       .init(color: c.lo.color, location: 0.68), .init(color: c.fill.color, location: 0.86), .init(color: c.hi.color, location: 1)])
        var dark = Path(), light = Path()
        var y = rect.minY
        while y < rect.maxY {
            let x = rng.value(rect.minX - rect.width * 0.3, rect.maxX), w = rng.value(rect.width * 0.3, rect.width)
            let line = CGRect(x: x, y: y, width: w, height: 0.5)
            if Bool.random(using: &rng) { dark.addRect(line) } else { light.addRect(line) }
            y += rng.value(0.5, 1.2)
        }
        ctx.fill(dark, with: .color(c.lo.color.opacity(0.32)))
        ctx.fill(light, with: .color(c.hi.color.opacity(0.4)))
    }

    /// Tafetá: fios que passam alternadamente por cima e por baixo.
    private func weave(_ ctx: GraphicsContext) {
        let c = colors, pitch: CGFloat = 3.5
        vertical(ctx, [c.fill, c.fill2])
        var warp = Path(), weft = Path()
        var row = 0
        for y in stride(from: rect.minY, to: rect.maxY, by: pitch) {
            for x in stride(from: rect.minX + (row % 2 == 0 ? 0 : pitch), to: rect.maxX, by: pitch * 2) {
                weft.addRect(CGRect(x: x + 0.3, y: y + pitch * 0.32, width: pitch * 1.4, height: pitch * 0.4))
                warp.addRect(CGRect(x: x + pitch * 1.32, y: y - pitch * 0.2, width: pitch * 0.4, height: pitch * 1.3))
            }
            row += 1
        }
        ctx.fill(warp, with: .color(c.lo.color.opacity(0.85)))
        ctx.fill(weft, with: .color((c.isDark ? c.hi : c.lo).color.opacity(c.isDark ? 0.75 : 0.5)))
    }

    /// Veios longos que contornam um nó.
    private func wood(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let c = colors
        vertical(ctx, [c.fill, c.fill2, c.fill])
        // O nó fica junto a um dos lados, longe do ícone e do texto.
        let knot = CGPoint(x: rect.minX + rect.width * (Bool.random(using: &rng) ? 0.13 : 0.87), y: rect.minY + rect.height * rng.value(0.2, 0.8))
        let phase = rng.value(0, 6), bulge = side * 0.13, reach = side * 0.24
        var y = rect.minY - side * 0.1
        while y < rect.maxY + side * 0.1 {
            let y0 = y
            let grain = Path { p in
                for i in 0...36 {
                    let x = rect.minX + rect.width * CGFloat(i) / 36
                    let dx = (x - knot.x) / reach, dy = (y0 - knot.y) / reach
                    let push = bulge * exp(-dx * dx - dy * dy * 0.6) * (y0 < knot.y ? -1 : 1)
                    let q = CGPoint(x: x, y: y0 + push + sin(x / side * 3 + phase + y0 * 0.015) * side * 0.022)
                    if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                }
            }
            let bold = rng.value(0, 1)
            ctx.stroke(grain, with: .color((bold > 0.85 && c.isDark ? c.hi : c.lo).color.opacity(0.45 + bold * 0.5)), lineWidth: 0.6 + bold * 1.5)
            y += rng.value(side * 0.025, side * 0.06)
        }
        let eye = CGRect(x: knot.x - bulge * 0.55, y: knot.y - bulge * 0.3, width: bulge * 1.1, height: bulge * 0.6)
        ctx.stroke(Path(ellipseIn: eye), with: .color(c.lo.color), lineWidth: 1.4)
        ctx.fill(Path(ellipseIn: eye.insetBy(dx: bulge * 0.25, dy: bulge * 0.13)), with: .color(c.lo.color))
    }

    private func stone(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let c = colors
        diagonal(ctx, [.init(color: c.hi.color, location: 0), .init(color: c.fill.color, location: 0.4), .init(color: c.fill2.color, location: 1)])
        var dark = Path(), light = Path()
        for _ in 0..<Int(rect.width * rect.height / 42) {
            let p = rng.point(in: rect), r = rng.value(0.4, 1.5)
            let chip = Path { q in
                q.move(to: CGPoint(x: p.x - r, y: p.y))
                q.addLine(to: CGPoint(x: p.x + rng.value(-r, r) * 0.5, y: p.y - r))
                q.addLine(to: CGPoint(x: p.x + r, y: p.y + rng.value(-r, r) * 0.5))
                q.addLine(to: CGPoint(x: p.x, y: p.y + r))
                q.closeSubpath()
            }
            if rng.value(0, 1) < 0.62 { dark.addPath(chip) } else { light.addPath(chip) }
        }
        ctx.fill(dark, with: .color(c.lo.color))
        ctx.fill(light, with: .color(c.hi.color))
        // Uma fenda de aresta a aresta.
        var x = rect.minX + rect.width * rng.value(0.6, 0.85), y = rect.minY
        let crack = Path { q in
            q.move(to: CGPoint(x: x, y: y))
            while y < rect.maxY { x += rng.value(-side * 0.06, side * 0.08); y += rng.value(side * 0.05, side * 0.12); q.addLine(to: CGPoint(x: x, y: y)) }
        }
        ctx.stroke(crack, with: .color(c.lo.color), lineWidth: 1.1)
        ctx.stroke(crack.offsetBy(dx: 1, dy: 0.6), with: .color(c.hi.color.opacity(0.8)), lineWidth: 0.7)
    }

    /// Três nervuras de apoio junto à base.
    private func grip(_ ctx: GraphicsContext) {
        for i in 0..<3 {
            let w = side * (0.34 - CGFloat(i) * 0.07)
            let bar = CGRect(x: rect.midX - w / 2, y: rect.maxY - side * (0.1 - CGFloat(i) * 0.028), width: w, height: max(1.2, side * 0.013))
            ctx.fill(Path(roundedRect: bar.offsetBy(dx: 0, dy: 1), cornerRadius: 1), with: .color(colors.lo.color))
            ctx.fill(Path(roundedRect: bar, cornerRadius: 1), with: .color(colors.hi.color))
        }
    }

    /// Grão de pele: células irregulares separadas por vincos.
    private func leather(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let c = colors, cell: CGFloat = 6
        radial(ctx, [c.hi, c.fill, c.fill2, c.lo], at: UnitPoint(x: 0.4, y: 0.35), reach: 0.85)
        var creases = Path()
        var nodes: [[CGPoint]] = []
        for y in stride(from: rect.minY - cell, through: rect.maxY + cell, by: cell) {
            nodes.append(stride(from: rect.minX - cell, through: rect.maxX + cell, by: cell).map {
                CGPoint(x: $0 + rng.value(-2.6, 2.6), y: y + rng.value(-2.6, 2.6))
            })
        }
        for i in nodes.indices.dropLast() {
            for j in nodes[i].indices.dropLast() {
                if rng.value(0, 1) < 0.8 { creases.move(to: nodes[i][j]); creases.addLine(to: nodes[i][j + 1]) }
                if rng.value(0, 1) < 0.8 { creases.move(to: nodes[i][j]); creases.addLine(to: nodes[i + 1][j]) }
            }
        }
        ctx.stroke(creases.offsetBy(dx: 0.6, dy: 0.8), with: .color(c.hi.color.opacity(0.55)), lineWidth: 0.7)
        ctx.stroke(creases, with: .color(c.lo.color.opacity(0.75)), lineWidth: 0.9)
    }

    /// Areia penteada: grãos alinhados em ondas paralelas.
    private func sand(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let c = colors
        vertical(ctx, [c.fill, c.fill2])
        var dark = Path(), light = Path()
        let gap = max(6, side * 0.062), phase = rng.value(0, 6)
        for y in stride(from: rect.minY - gap * 2, to: rect.maxY + gap * 2, by: gap) {
            for x in stride(from: rect.minX, to: rect.maxX, by: 1.7) {
                let wave = sin(x / side * 5 + phase + y * 0.012) * gap * 0.9
                let d = CGRect(x: x, y: y + wave + rng.value(-1.3, 1.3), width: 1.1, height: 1.1)
                dark.addRect(d)
                if rng.value(0, 1) < 0.5 { light.addRect(d.offsetBy(dx: 0, dy: gap * 0.4)) }
            }
        }
        ctx.fill(light, with: .color(c.hi.color))
        ctx.fill(dark, with: .color(c.lo.color.opacity(0.85)))
    }

    /// Facetas que partem de um ponto fora do centro.
    private func ice(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let c = colors
        let hub = CGPoint(x: rect.minX + rect.width * rng.value(0.3, 0.7), y: rect.minY + rect.height * rng.value(0.25, 0.6))
        let reach = hypot(rect.width, rect.height), count = 9
        var angle = rng.value(0, 1)
        let step = 2 * CGFloat.pi / CGFloat(count)
        let angles = (0..<count).map { _ in defer { angle += step }; return angle + rng.value(-0.22, 0.22) }
        let shades = [c.hi, c.fill, c.lo, c.fill2, c.hi, c.lo, c.fill, c.fill2, c.lo]
        for i in 0..<count {
            let a = angles[i], b = angles[(i + 1) % count]
            let p1 = CGPoint(x: hub.x + cos(a) * reach, y: hub.y + sin(a) * reach), p2 = CGPoint(x: hub.x + cos(b) * reach, y: hub.y + sin(b) * reach)
            ctx.fill(Path { $0.addLines([hub, p1, p2]) }, with: .linearGradient(Gradient(colors: [shades[i].color, c.fill.color]), startPoint: hub, endPoint: p1))
            ctx.stroke(Path { $0.addLines([hub, p1]) }, with: .color(c.hi.color), lineWidth: 0.9)
            ctx.stroke(Path { $0.addLines([hub, p1]) }.offsetBy(dx: 1, dy: 1), with: .color(c.lo.color), lineWidth: 0.6)
        }
    }

    private func glass(_ ctx: GraphicsContext) {
        let c = colors
        diagonal(ctx, [.init(color: c.hi.color, location: 0), .init(color: c.fill.color, location: 0.45), .init(color: c.lo.color, location: 1)])
        func streak(_ x: CGFloat, _ w: CGFloat, _ opacity: Double) {
            let slant = rect.height * 0.5
            ctx.fill(Path { p in
                p.addLines([CGPoint(x: rect.minX + rect.width * x + slant, y: rect.minY), CGPoint(x: rect.minX + rect.width * (x + w) + slant, y: rect.minY),
                            CGPoint(x: rect.minX + rect.width * (x + w) - slant, y: rect.maxY), CGPoint(x: rect.minX + rect.width * x - slant, y: rect.maxY)])
            }, with: .color(c.hi.color.opacity(opacity)))
        }
        streak(0.1, 0.24, 0.75); streak(0.4, 0.06, 0.6)
    }

    /// Aguada de tinta: manchas de pincel e tracejado manual num canto.
    private func inkWash(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let c = colors
        ctx.fill(Path(rect), with: .color(c.fill.color))
        var wash = ctx
        wash.addFilter(.blur(radius: side * 0.035))
        for i in 0..<4 {
            let y = rect.minY + rect.height * (0.2 + CGFloat(i) * 0.22)
            let stroke = Path { p in
                p.move(to: CGPoint(x: rect.minX - 5, y: y + rng.value(-6, 6)))
                p.addQuadCurve(to: CGPoint(x: rect.maxX + 5, y: y + rng.value(-8, 8)), control: CGPoint(x: rect.midX, y: y + rng.value(-14, 14)))
            }
            wash.stroke(stroke, with: .color((i % 2 == 0 ? c.lo : c.fill2).color.opacity(0.32)), lineWidth: side * rng.value(0.06, 0.13))
        }
        var hatch = Path()
        for i in 0..<9 {
            let d = side * (0.06 + 0.035 * CGFloat(i))
            hatch.move(to: CGPoint(x: rect.maxX - d + rng.value(-1.5, 1.5), y: rect.maxY))
            hatch.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - d + rng.value(-1.5, 1.5)))
        }
        ctx.stroke(hatch, with: .color(c.border.color.opacity(0.55)), lineWidth: 0.9)
    }

    private func velvet(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let c = colors
        radial(ctx, [c.lo, c.lo, c.fill2, c.hi], at: UnitPoint(x: 0.5, y: 0.55), reach: 0.75)
        var nap = Path()
        for _ in 0..<Int(rect.width * rect.height / 26) {
            let p = rng.point(in: rect)
            nap.addRect(CGRect(x: p.x, y: p.y, width: 0.6, height: rng.value(2, 5)))
        }
        ctx.fill(nap, with: .color(c.fill.color.opacity(0.55)))
        rim(ctx, c.hi, width: side * 0.07, blur: side * 0.03, opacity: 0.9)
    }
}
