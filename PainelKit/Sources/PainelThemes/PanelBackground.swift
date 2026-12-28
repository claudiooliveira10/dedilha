import SwiftUI
import PainelModel

/// Fundo do painel: cor e motivo do tema. Desenhado uma vez; parado enquanto o tema e o tamanho não mudarem.
public struct PanelBackground: View {
    @Environment(\.panelTheme) private var theme
    public init() {}
    public var body: some View { BackgroundCanvas(theme: theme).equatable().accessibilityHidden(true) }
}

private struct BackgroundCanvas: View, Equatable {
    let theme: ResolvedTheme

    var body: some View {
        if theme.increasedContrast {
            theme.background
        } else if theme.theme.pattern == .malha, #available(iOS 18, macOS 15, *) {
            mesh
        } else {
            Canvas(opaque: true) { ctx, size in PatternPainter(theme: theme, size: size).paint(ctx) }
        }
    }

    @available(iOS 18, macOS 15, *) private var mesh: some View {
        let a = theme.background, b = theme.background2, m = theme.motif.color
        let soft = theme.bg.mixed(theme.motif, 0.5).color
        return MeshGradient(width: 4, height: 3, points: [
            [0, 0], [0.3, 0], [0.7, 0], [1, 0],
            [0, 0.45], [0.28, 0.3], [0.74, 0.62], [1, 0.5],
            [0, 1], [0.35, 1], [0.66, 1], [1, 1],
        ], colors: [a, soft, a, b, m, a, m, a, a, b, soft, a])
    }
}

struct PatternPainter {
    let theme: ResolvedTheme
    let size: CGSize
    var rect: CGRect { CGRect(origin: .zero, size: size) }
    var bg: RGB { theme.bg }
    private var bg2: RGB { theme.bg2 }
    var m: RGB { theme.motif }

    func paint(_ ctx: GraphicsContext) {
        guard size.width > 1, size.height > 1 else { return }
        var rng = SeededRandom(theme.theme.id.utf8.reduce(7) { ($0 &* 31 &+ Int($1)) & 0xFFFFFF })
        base(ctx)
        switch theme.theme.pattern {
        case .liso: plain(ctx)
        case .gradiente: glow(ctx)
        case .malha: glow(ctx) // só antes do iOS 18: os outros usam MeshGradient
        case .grao: grain(ctx, &rng)
        case .riscas: stripes(ctx, &rng)
        case .quadricula: grid(ctx, &rng)
        case .ondas: pavement(ctx)
        case .curvas: contours(ctx, &rng)
        case .arcos: arches(ctx)
        case .veios: veins(ctx, &rng)
        case .trama: basket(ctx)
        case .xadrez: checks(ctx)
        case .triangulos: triangles(ctx, &rng)
        case .favos: honeycomb(ctx, &rng)
        case .escamas: scales(ctx)
        case .gotas: drops(ctx, &rng)
        case .estrelas: frost(ctx, &rng)
        case .terrazzo: terrazzo(ctx, &rng)
        case .azulejo: tiles(ctx)
        case .vitral: stainedGlass(ctx, &rng)
        case .labirinto: maze(ctx, &rng)
        case .folhagem: foliage(ctx, &rng)
        case .codigo: code(ctx, &rng)
        case .circuito: circuit(ctx, &rng)
        case .pixeis: pixels(ctx, &rng)
        case .dados: dice(ctx, &rng)
        case .luzes: lights(ctx)
        case .emblema: emblem(ctx, &rng)
        }
    }

    // MARK: Utilitários

    func ink(_ t: Double) -> GraphicsContext.Shading { .color(bg.mixed(m, t).color) }

    private func base(_ ctx: GraphicsContext) {
        ctx.fill(Path(rect), with: .linearGradient(Gradient(colors: [bg.color, bg2.color]), startPoint: .zero, endPoint: CGPoint(x: size.width * 0.4, y: size.height)))
    }

    /// Centros de uma malha que cobre todo o painel, com metade de um passo de folga.
    func cells(_ dx: CGFloat, _ dy: CGFloat, stagger: Bool = false, _ body: (CGPoint, Int, Int) -> Void) {
        for j in -1...Int(size.height / dy) + 2 {
            for i in -1...Int(size.width / dx) + 2 {
                body(CGPoint(x: CGFloat(i) * dx + (stagger && j % 2 != 0 ? dx / 2 : 0), y: CGFloat(j) * dy), i, j)
            }
        }
    }

    func circle(_ c: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }

    func polygon(_ c: CGPoint, _ r: CGFloat, sides: Int, turn: CGFloat = 0) -> Path {
        Path { p in
            p.addLines((0..<sides).map { let a = turn + CGFloat($0) * 2 * .pi / CGFloat(sides); return CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r) })
            p.closeSubpath()
        }
    }

    private func radial(_ ctx: GraphicsContext, _ inner: RGB, _ outer: RGB, at u: UnitPoint, reach: CGFloat) {
        ctx.fill(Path(rect), with: .radialGradient(Gradient(colors: [inner.color, outer.color]), center: CGPoint(x: size.width * u.x, y: size.height * u.y),
                                                  startRadius: 0, endRadius: max(size.width, size.height) * reach))
    }

    // MARK: Motivos

    /// Liso: só a luz muda com o material (brilho de estúdio, foco, ou cor pura).
    private func plain(_ ctx: GraphicsContext) {
        switch theme.theme.material {
        case .ceramica, .vidro: radial(ctx, bg, bg2.mixed(m, 0.35), at: UnitPoint(x: 0.35, y: 0.1), reach: 0.95)
        case .esmalte: radial(ctx, bg, bg2, at: .top, reach: 0.9)
        case .contorno where theme.theme.border == .brilho:
            let c = CGPoint(x: size.width * 0.5, y: size.height * 1.05), r = max(size.width, size.height) * 0.62
            var halo = ctx
            halo.addFilter(.blur(radius: r * 0.07))
            halo.stroke(circle(c, r), with: .color(limited(theme.base.accent).color), lineWidth: r * 0.09)
            ctx.fill(circle(c, r * 0.985), with: .color(bg.color))
        case .tinta: // margem de folha de herbário
            ctx.stroke(Path(rect.insetBy(dx: 7, dy: 7)), with: ink(0.8), lineWidth: 1)
            ctx.stroke(Path(rect.insetBy(dx: 11, dy: 11)), with: ink(0.5), lineWidth: 0.7)
        default: break
        }
    }

    private func glow(_ ctx: GraphicsContext) {
        radial(ctx, bg.mixed(m, 0.55), bg, at: UnitPoint(x: 0.15, y: 1), reach: 0.75)
        var veil = ctx
        veil.blendMode = theme.backgroundScheme == .dark ? .lighten : .darken
        radial(veil, bg2.mixed(m, 0.4), bg, at: UnitPoint(x: 0.95, y: 0), reach: 0.6)
    }

    private func grain(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        radial(ctx, bg2, bg, at: UnitPoint(x: 0.5, y: 0.35), reach: 0.75)
        var fine = Path(), coarse = Path()
        for _ in 0..<Int(size.width * size.height / 60) {
            let p = rng.point(in: rect)
            fine.addRect(CGRect(x: p.x, y: p.y, width: 1, height: 1))
        }
        switch theme.theme.material {
        case .tinta: // rasto do apagador
            var dust = ctx
            dust.addFilter(.blur(radius: 22))
            for _ in 0..<5 {
                let a = rng.point(in: rect), b = CGPoint(x: a.x + rng.value(-300, 300), y: a.y + rng.value(-80, 80))
                dust.stroke(Path { $0.move(to: a); $0.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2, y: a.y - 90)) }, with: ink(0.45), style: StrokeStyle(lineWidth: 54, lineCap: .round))
            }
        case .madeira: // grãos de café
            for _ in 0..<Int(size.width * size.height / 5200) {
                let p = rng.point(in: rect), a = rng.value(0, .pi)
                var bean = ctx
                bean.translateBy(x: p.x, y: p.y); bean.rotate(by: .radians(a))
                let shape = Path(ellipseIn: CGRect(x: -13, y: -9, width: 26, height: 18))
                bean.fill(shape, with: ink(0.35)); bean.stroke(shape, with: ink(0.75), lineWidth: 1)
                bean.stroke(Path { $0.move(to: CGPoint(x: -12, y: 0)); $0.addCurve(to: CGPoint(x: 12, y: 0), control1: CGPoint(x: -4, y: -6), control2: CGPoint(x: 4, y: 6)) }, with: ink(1), lineWidth: 1.4)
            }
        case .veludo: // tufos de musgo
            for _ in 0..<Int(size.width * size.height / 900) {
                let p = rng.point(in: rect)
                for k in -2...2 { coarse.move(to: p); coarse.addLine(to: CGPoint(x: p.x + CGFloat(k) * rng.value(1.5, 3), y: p.y - rng.value(5, 10))) }
            }
        default:
            for _ in 0..<Int(size.width * size.height / 420) {
                let p = rng.point(in: rect), a = rng.value(0, .pi), l = rng.value(4, 11)
                coarse.move(to: p); coarse.addQuadCurve(to: CGPoint(x: p.x + cos(a) * l, y: p.y + sin(a) * l), control: CGPoint(x: p.x + rng.value(-4, 4), y: p.y + rng.value(-4, 4)))
            }
        }
        ctx.stroke(coarse, with: ink(0.55), lineWidth: 1)
        ctx.fill(fine, with: ink(0.5))
    }

    /// Riscas: o material decide que riscas são (pauta, pregas, tábuas, escovado, bandas ou chuva).
    private func stripes(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        switch theme.theme.material {
        case .tinta: // pauta de cinco linhas
            var staff = Path()
            for top in stride(from: CGFloat(26), to: size.height, by: 104) {
                for l in 0..<5 { staff.addRect(CGRect(x: 0, y: top + CGFloat(l) * 11, width: size.width, height: 1)) }
                for x in stride(from: size.width * 0.25, to: size.width, by: size.width * 0.25) { staff.addRect(CGRect(x: x, y: top, width: 1, height: 45)) }
            }
            ctx.fill(staff, with: ink(0.9))
        case .tecido: // pregas de cortina
            var x: CGFloat = -20
            while x < size.width {
                let w = rng.value(44, 78)
                let fold = CGRect(x: x, y: 0, width: w + 1, height: size.height)
                ctx.fill(Path(fold), with: .linearGradient(Gradient(stops: [
                    .init(color: bg.lightened(by: -0.05).color, location: 0), .init(color: bg2.color, location: 0.3), .init(color: bg.mixed(m, 0.95).color, location: 0.55),
                    .init(color: bg2.color, location: 0.75), .init(color: bg.lightened(by: -0.05).color, location: 1)]),
                    startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + w, y: 0)))
                x += w
            }
        case .madeira: // tábuas do casco, com pregos
            for (i, y) in stride(from: CGFloat(0), to: size.height, by: 62).enumerated() {
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 62)), with: .linearGradient(
                    Gradient(colors: [bg.mixed(m, 0.5).color, bg.color]), startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + 62)))
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1.5)), with: ink(1))
                for x in stride(from: CGFloat(i % 2 == 0 ? 40 : 170), to: size.width, by: 260) {
                    ctx.fill(circle(CGPoint(x: x, y: y + 14), 2.6), with: ink(1)); ctx.fill(circle(CGPoint(x: x, y: y + 48), 2.6), with: ink(1))
                }
            }
        case .esmalte: // faixas largas do farol
            for x in stride(from: -size.height, to: size.width, by: 150) {
                let band = Path { $0.addLines([CGPoint(x: x, y: size.height), CGPoint(x: x + size.height * 0.5, y: 0), CGPoint(x: x + size.height * 0.5 + 75, y: 0), CGPoint(x: x + 75, y: size.height)]) }
                ctx.fill(band, with: ink(0.38))
            }
        default: metalStripes(ctx, &rng)
        }
    }

    private func metalStripes(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        if theme.theme.border == .cantos { // chuva oblíqua
            var rain = Path()
            for _ in 0..<Int(size.width * size.height / 1500) {
                let p = rng.point(in: rect), l = rng.value(18, 70)
                rain.move(to: p); rain.addLine(to: CGPoint(x: p.x - l * 0.28, y: p.y + l))
            }
            radial(ctx, bg2.mixed(m, 0.55), bg, at: UnitPoint(x: 0.7, y: 0), reach: 0.7)
            ctx.stroke(rain, with: ink(0.6), lineWidth: 1)
            return
        }
        guard theme.theme.shape != .octogono else { // chapa canelada, com parafusos
            for x in stride(from: CGFloat(0), to: size.width, by: 26) {
                ctx.fill(Path(CGRect(x: x, y: 0, width: 26, height: size.height)), with: .linearGradient(
                    Gradient(colors: [bg.color, bg.mixed(m, 0.65).color, bg.color]), startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + 26, y: 0)))
            }
            for x in [13, size.width - 13] { for y in stride(from: CGFloat(20), to: size.height, by: 90) {
                ctx.fill(circle(CGPoint(x: x, y: y), 6), with: ink(1))
                ctx.stroke(Path { $0.move(to: CGPoint(x: x - 4, y: y - 3)); $0.addLine(to: CGPoint(x: x + 4, y: y + 3)) }, with: .color(bg.color), lineWidth: 1.6)
            } }
            return
        }
        var a = Path(), b = Path()
        for y in stride(from: CGFloat(0), to: size.height, by: 1.5) {
            let line = CGRect(x: rng.value(-size.width * 0.5, size.width * 0.8), y: y, width: rng.value(size.width * 0.3, size.width), height: 0.8)
            if Bool.random(using: &rng) { a.addRect(line) } else { b.addRect(line) }
        }
        ctx.fill(a, with: ink(0.5)); ctx.fill(b, with: .color(bg.lightened(by: 0.05).color))
    }

    /// Quadrícula: talhos de sal, caixilhos de estufa, réguas de canal, papel milimétrico ou desenho técnico.
    private func grid(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        func lines(_ step: CGFloat, _ shade: GraphicsContext.Shading, _ width: CGFloat, vertical: Bool = true, horizontal: Bool = true) {
            var p = Path()
            if vertical { for x in stride(from: CGFloat(0), through: size.width, by: step) { p.addRect(CGRect(x: x - width / 2, y: 0, width: width, height: size.height)) } }
            if horizontal { for y in stride(from: CGFloat(0), through: size.height, by: step) { p.addRect(CGRect(x: 0, y: y - width / 2, width: size.width, height: width)) } }
            ctx.fill(p, with: shade)
        }
        switch theme.theme.material {
        case .areia:
            cells(118, 84, stagger: true) { c, _, _ in
                let pan = CGRect(x: c.x, y: c.y, width: 110, height: 76)
                ctx.fill(Path(roundedRect: pan, cornerRadius: 5), with: ink(Double(rng.value(0.1, 0.75))))
                ctx.fill(Path(ellipseIn: CGRect(x: pan.midX - 30, y: pan.midY - 12, width: 60, height: 24)), with: .color(bg.lightened(by: 0.02).color.opacity(0.6)))
            }
        case .borracha:
            lines(72, ink(0.9), 2, horizontal: false)
            lines(72, .color(bg.lightened(by: -0.06).color), 1, horizontal: false)
            var ticks = Path()
            for x in stride(from: CGFloat(36), to: size.width, by: 72) {
                ticks.addRect(CGRect(x: x - 1, y: 0, width: 2, height: size.height))
                for (i, y) in stride(from: CGFloat(12), to: size.height, by: 12).enumerated() { let w: CGFloat = i % 5 == 0 ? 11 : 5; ticks.addRect(CGRect(x: x - w, y: y, width: w * 2, height: 1)) }
            }
            ctx.fill(ticks, with: ink(0.5))
        case .madeira:
            lines(8, ink(0.28), 0.6); lines(40, ink(0.6), 0.8); lines(80, ink(1), 1.2)
        case .contorno where theme.theme.border == .dupla:
            for y in stride(from: CGFloat(0), to: size.height, by: 168) { for x in stride(from: CGFloat(0), to: size.width, by: 112) {
                let pane = CGRect(x: x + 4, y: y + 4, width: 104, height: 160)
                ctx.fill(Path(pane), with: .linearGradient(Gradient(colors: [bg.mixed(m, 0.55).color, bg.color]), startPoint: pane.origin, endPoint: CGPoint(x: pane.maxX, y: pane.maxY)))
                ctx.stroke(Path(pane), with: ink(0.9), lineWidth: 1.4)
            } }
        default:
            lines(24, ink(0.4), 0.6); lines(120, ink(0.8), 1)
            var marks = Path()
            cells(120, 120) { c, _, _ in
                marks.addRect(CGRect(x: c.x - 7, y: c.y - 1, width: 14, height: 2)); marks.addRect(CGRect(x: c.x - 1, y: c.y - 7, width: 2, height: 14))
            }
            ctx.fill(marks, with: ink(1))
        }
    }

    /// Ondas de calçada: faixas claras e escuras que se alternam.
    private func pavement(_ ctx: GraphicsContext) {
        let gap: CGFloat = 92, amp: CGFloat = 24, length: CGFloat = 170
        for (i, y) in stride(from: -gap, to: size.height + gap, by: gap).enumerated() {
            let phase = CGFloat(i % 2) * .pi
            let band = Path { p in
                let xs = Array(stride(from: CGFloat(0), through: size.width + 6, by: 6))
                p.addLines(xs.map { CGPoint(x: $0, y: y + sin($0 / length * 2 * .pi + phase) * amp) }
                    + xs.reversed().map { CGPoint(x: $0, y: y + gap * 0.48 + sin($0 / length * 2 * .pi + phase + 0.9) * amp) })
                p.closeSubpath()
            }
            ctx.fill(band, with: ink(1))
        }
        // Juntas entre as pedras, por cima das duas cores.
        var joints = Path()
        cells(15, 15, stagger: true) { c, _, _ in
            joints.addRect(CGRect(x: c.x, y: c.y, width: 15, height: 0.8)); joints.addRect(CGRect(x: c.x, y: c.y, width: 0.8, height: 15))
        }
        ctx.fill(joints, with: .color(bg.mixed(m, 0.45).color))
    }

    /// Curvas de nível: linhas de profundidade no mar, dunas cheias na areia.
    private func contours(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let filled = theme.theme.material == .areia
        let step: CGFloat = filled ? 58 : 26, a = rng.value(0, 6), b = rng.value(0, 6)
        for (i, y) in stride(from: -80, to: size.height + 80, by: step).enumerated() {
            let pts = stride(from: CGFloat(0), through: size.width + 8, by: 8).map { x in
                CGPoint(x: x, y: y + sin(x / 210 + a + y * 0.004) * 34 + sin(x / 87 + b + y * 0.011) * 13)
            }
            if filled {
                let dune = Path { $0.addLines(pts + [CGPoint(x: size.width + 8, y: size.height + 90), CGPoint(x: 0, y: size.height + 90)]); $0.closeSubpath() }
                ctx.fill(dune, with: .linearGradient(Gradient(colors: [bg.mixed(m, 0.85).color, bg.mixed(m, 0.1).color]),
                                                    startPoint: CGPoint(x: 0, y: y - 30), endPoint: CGPoint(x: 0, y: y + step + 20)))
            } else {
                ctx.stroke(Path { $0.addLines(pts) }, with: ink(i % 4 == 0 ? 0.95 : 0.4), lineWidth: i % 4 == 0 ? 1.8 : 1)
            }
        }
    }

    /// Arcos concêntricos: anéis de mineral a partir de cantos, ou leques.
    private func arches(_ ctx: GraphicsContext) {
        if theme.theme.material == .pedra {
            for (u, v, reach) in [(0.12, 0.2, 1.0), (0.95, 0.85, 0.8)] as [(CGFloat, CGFloat, CGFloat)] {
                let c = CGPoint(x: size.width * u, y: size.height * v), top = max(size.width, size.height) * 0.62 * reach
                for (i, r) in stride(from: top, to: 6, by: -15).enumerated() {
                    ctx.fill(circle(c, r + sin(CGFloat(i) * 1.7) * 4), with: ink([0.1, 0.75, 0.3, 0.95, 0.5][i % 5]))
                }
            }
            return
        }
        let r: CGFloat = 62
        for j in -1...Int(size.height / (r * 0.5)) + 3 {
            for i in -1...Int(size.width / (r * 2)) + 1 {
                let c = CGPoint(x: CGFloat(i) * r * 2 + (j % 2 == 0 ? 0 : r) + r, y: CGFloat(j) * r * 0.5)
                for k in 0..<4 { ctx.fill(circle(c, r * (1 - CGFloat(k) * 0.24)), with: k % 2 == 0 ? .color(bg.color) : ink(0.55)); ctx.stroke(circle(c, r * (1 - CGFloat(k) * 0.24)), with: ink(0.75), lineWidth: 1) }
            }
        }
    }

    /// Veios: mármore com ramificações, ou anéis longos de madeira.
    private func veins(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        if theme.theme.material == .madeira {
            var y: CGFloat = -60
            while y < size.height + 60 {
                let y0 = y, w = rng.value(0.8, 3.4)
                let line = Path { $0.addLines(stride(from: CGFloat(0), through: size.width + 10, by: 10).map { x in
                    CGPoint(x: x, y: y0 + sin(x / 260 + y0 * 0.006) * 30 + sin(x / 90 + y0 * 0.02) * 5)
                }) }
                ctx.stroke(line, with: ink(Double(rng.value(0.25, 0.9))), lineWidth: w)
                y += rng.value(6, 17)
            }
            return
        }
        var cloud = ctx
        cloud.addFilter(.blur(radius: 26))
        for _ in 0..<7 {
            var p = CGPoint(x: rng.value(-40, size.width), y: -20)
            let slope = rng.value(0.25, 0.9)
            var pts = [p]
            while p.y < size.height + 20 { p.x += slope * rng.value(4, 44) - 4; p.y += rng.value(14, 34); pts.append(p) }
            let vein = Path { $0.addLines(pts) }
            cloud.stroke(vein, with: ink(0.6), lineWidth: 26)
            ctx.stroke(vein, with: ink(1), style: StrokeStyle(lineWidth: rng.value(0.8, 2.2), lineJoin: .round))
            for q in pts where rng.value(0, 1) < 0.3 {
                ctx.stroke(Path { $0.move(to: q); $0.addQuadCurve(to: CGPoint(x: q.x + rng.value(-80, 80), y: q.y + rng.value(20, 80)), control: CGPoint(x: q.x + rng.value(-20, 20), y: q.y + 30)) }, with: ink(0.7), lineWidth: 0.7)
            }
        }
    }

    /// Entrançado de cesto: feixes de fios cruzados.
    private func basket(_ ctx: GraphicsContext) {
        let s: CGFloat = 26
        cells(s, s) { c, i, j in
            for k in 0..<3 {
                let o = 2 + CGFloat(k) * s / 3, thread = s / 3 - 1.6
                let r = (i + j) % 2 == 0 ? CGRect(x: c.x, y: c.y + o, width: s, height: thread) : CGRect(x: c.x + o, y: c.y, width: thread, height: s)
                ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: ink((i + j) % 2 == 0 ? 0.32 : 0.62))
            }
        }
    }

    /// Xadrez: tablete em relevo, cubos axonométricos ou casas planas.
    private func checks(_ ctx: GraphicsContext) {
        if theme.theme.depth == .extrusao {
            let r: CGFloat = 38, h = r * 0.866
            cells(h * 2, r * 1.5, stagger: true) { c, _, _ in
                func pt(_ d: Double) -> CGPoint { CGPoint(x: c.x + cos(d * .pi / 180) * r, y: c.y + sin(d * .pi / 180) * r) }
                for (k, t) in [(-90.0, 0.05), (30.0, 0.65), (150.0, 0.35)] {
                    ctx.fill(Path { $0.addLines([c, pt(k - 60), pt(k), pt(k + 60)]); $0.closeSubpath() }, with: ink(t))
                }
            }
        } else if theme.theme.material == .esmalte {
            let s: CGFloat = 74
            cells(s, s * 0.7) { c, _, _ in
                let r = CGRect(x: c.x + 2, y: c.y + 2, width: s - 4, height: s * 0.7 - 4)
                ctx.fill(Path(roundedRect: r, cornerRadius: 4), with: ink(0.75))
                ctx.fill(Path(roundedRect: r.offsetBy(dx: 1.5, dy: 1.5), cornerRadius: 4), with: ink(0.22))
                ctx.fill(Path(roundedRect: r.insetBy(dx: 9, dy: 8), cornerRadius: 3), with: ink(0.42))
            }
        } else {
            let s: CGFloat = 44
            var dark = Path()
            cells(s, s) { c, i, j in if (i + j) % 2 == 0 { dark.addRect(CGRect(x: c.x, y: c.y, width: s, height: s)) } }
            ctx.fill(dark, with: ink(0.32))
        }
    }

    private func triangles(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let s: CGFloat = theme.theme.material == .contorno ? 46 : 92, h = s * 0.866
        let outlined = theme.theme.material == .contorno
        cells(s, h, stagger: true) { c, _, _ in
            let up = Path { $0.addLines([c, CGPoint(x: c.x + s, y: c.y), CGPoint(x: c.x + s / 2, y: c.y - h)]); $0.closeSubpath() }
            let down = Path { $0.addLines([c, CGPoint(x: c.x + s, y: c.y), CGPoint(x: c.x + s / 2, y: c.y + h)]); $0.closeSubpath() }
            if outlined {
                ctx.stroke(up, with: ink(0.65), lineWidth: 0.9)
            } else {
                ctx.fill(up, with: ink(Double(rng.value(0, 0.75)))); ctx.fill(down, with: ink(Double(rng.value(0, 0.75))))
            }
        }
    }

    private func honeycomb(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let r: CGFloat = 34, dx = r * 1.732, molten = theme.theme.material == .pedra
        cells(dx, r * 1.5, stagger: true) { c, _, _ in
            let v = Double(rng.value(0, 1))
            let cell = polygon(c, r - 2, sides: 6, turn: .pi / 6)
            ctx.fill(cell, with: molten ? ink(v * 0.5) : .radialGradient(Gradient(colors: [bg.color, bg.mixed(m, 0.25 + v * 0.6).color]), center: CGPoint(x: c.x, y: c.y - r * 0.3), startRadius: 0, endRadius: r * 1.15))
            ctx.stroke(cell, with: ink(molten ? 0.8 : 1), lineWidth: molten ? 1 : 2)
        }
    }

    private func scales(_ ctx: GraphicsContext) {
        let r: CGFloat = theme.theme.material == .borracha ? 17 : 32, rubber = theme.theme.material == .borracha
        for j in -2...Int(size.height / (r * 0.62)) + 3 {
            for i in -1...Int(size.width / (r * 2)) + 1 {
                let c = CGPoint(x: CGFloat(i) * r * 2 + (j % 2 == 0 ? 0 : r) + r, y: size.height + r - CGFloat(j) * r * 0.62)
                let scale = Path { $0.addArc(center: c, radius: r, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true); $0.closeSubpath() }
                let t = rubber ? 0.5 : 0.45 + 0.5 * sin(Double(i) * 0.9 + Double(j) * 0.37) * sin(Double(j) * 0.21)
                ctx.fill(scale, with: .radialGradient(Gradient(colors: [bg.color, bg.mixed(m, max(0.08, t)).color]), center: c, startRadius: r * 0.25, endRadius: r))
                ctx.stroke(scale, with: ink(rubber ? 0.5 : 0.9), lineWidth: 1)
            }
        }
    }

    /// Gotas de sumo, rodelas de citrino ou grainhas de figo, conforme o material.
    private func drops(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        var placed: [(CGPoint, CGFloat)] = []
        let material = theme.theme.material
        for _ in 0..<Int(size.width * size.height / 700) {
            let grow = pow(rng.value(0, 1), 2.4)
            let p = rng.point(in: rect), r = switch material {
            case .esmalte: grow * 34 + 26
            case .cera: grow * 9 + 7
            default: grow * 34 + 4
            }
            guard placed.allSatisfy({ hypot($0.0.x - p.x, $0.0.y - p.y) > $0.1 + r + 4 }) else { continue }
            placed.append((p, r))
            if material == .esmalte { slice(ctx, p, r, turn: rng.value(0, 1)); continue }
            if material == .cera { pip(ctx, p, r); continue }
            let drop = circle(p, r)
            ctx.fill(drop, with: .radialGradient(Gradient(colors: [bg.mixed(m, 0.15).color, bg.mixed(m, 0.8).color]), center: CGPoint(x: p.x - r * 0.35, y: p.y - r * 0.4), startRadius: 0, endRadius: r * 1.6))
            ctx.stroke(Path { $0.addArc(center: p, radius: r * 0.68, startAngle: .degrees(195), endAngle: .degrees(260), clockwise: false) }, with: .color(bg.lightened(by: 0.12).color.opacity(0.9)), style: StrokeStyle(lineWidth: max(1, r * 0.11), lineCap: .round))
        }
    }

    private func slice(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat, turn: CGFloat) {
        ctx.fill(circle(c, r), with: ink(0.75))
        ctx.fill(circle(c, r * 0.9), with: .color(bg.lightened(by: 0.03).color))
        for k in 0..<9 {
            let a = turn + CGFloat(k) * 2 * .pi / 9
            let segment = Path { p in
                p.move(to: CGPoint(x: c.x + cos(a) * r * 0.1, y: c.y + sin(a) * r * 0.1))
                p.addArc(center: c, radius: r * 0.8, startAngle: .radians(a - 0.27), endAngle: .radians(a + 0.27), clockwise: false)
                p.closeSubpath()
            }
            ctx.fill(segment, with: ink(0.4))
        }
    }

    /// Grainha em gota, a apontar para o centro do fruto.
    private func pip(_ ctx: GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        var seed = ctx
        seed.translateBy(x: c.x, y: c.y)
        seed.rotate(by: .radians(atan2(size.height * 0.5 - c.y, size.width * 0.5 - c.x)))
        let drop = Path { p in
            p.move(to: CGPoint(x: r, y: 0))
            p.addCurve(to: CGPoint(x: r, y: 0), control1: CGPoint(x: -r * 1.6, y: -r * 1.3), control2: CGPoint(x: -r * 1.6, y: r * 1.3))
        }
        seed.fill(drop, with: ink(0.75))
        seed.fill(circle(CGPoint(x: -r * 0.3, y: -r * 0.14), r * 0.17), with: .color(bg.lightened(by: 0.12).color))
    }

    /// Cristais de geada: seis braços com ramos, mais densos nos cantos.
    private func frost(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        for _ in 0..<Int(size.width * size.height / 5200) {
            let c = rng.point(in: rect)
            let edge = min(min(c.x, size.width - c.x) / size.width, min(c.y, size.height - c.y) / size.height)
            let r = rng.value(7, 20) * (edge < 0.18 ? 1.9 : 0.8)
            var arms = Path()
            let turn = rng.value(0, 1)
            for k in 0..<6 {
                let a = turn + CGFloat(k) * .pi / 3
                arms.move(to: c); arms.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
                for f in [0.45, 0.72] as [CGFloat] {
                    let q = CGPoint(x: c.x + cos(a) * r * f, y: c.y + sin(a) * r * f)
                    for side in [-0.9, 0.9] as [CGFloat] { arms.move(to: q); arms.addLine(to: CGPoint(x: q.x + cos(a + side) * r * 0.28, y: q.y + sin(a + side) * r * 0.28)) }
                }
            }
            ctx.stroke(arms, with: ink(edge < 0.18 ? 1 : 0.6), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
    }

    private func terrazzo(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let accent = theme.base.accent
        for _ in 0..<Int(size.width * size.height / 620) {
            let c = rng.point(in: rect), r = rng.value(3, 13), n = Int(rng.value(4, 7)), turn = rng.value(0, 6)
            let chip = Path { p in
                p.addLines((0..<n).map { let a = turn + CGFloat($0) * 2 * .pi / CGFloat(n); let q = r * rng.value(0.65, 1.1); return CGPoint(x: c.x + cos(a) * q * 1.35, y: c.y + sin(a) * q) })
                p.closeSubpath()
            }
            let pick = rng.value(0, 1)
            // A lasca de acento fica diluída até ao mesmo limite de luminosidade do motivo.
            ctx.fill(chip, with: pick < 0.45 ? ink(1) : pick < 0.8 ? ink(0.5) : .color(limited(accent).color))
        }
    }

    /// Mistura uma cor no fundo enquanto o texto do painel se mantiver legível.
    func limited(_ c: RGB) -> RGB {
        var last = bg
        for step in 1...20 {
            let next = bg.mixed(c, Double(step) / 40)
            guard next.contrast(with: RGB(hex: theme.theme.palette.textOnBackground)!) >= 4.6 else { break }
            last = next
        }
        return last
    }

    /// Azulejo: quatro quartos de flor que se completam entre peças, com cercadura.
    private func tiles(_ ctx: GraphicsContext) {
        let s: CGFloat = 96
        cells(s, s) { o, _, _ in
            let r = CGRect(x: o.x, y: o.y, width: s, height: s), c = CGPoint(x: r.midX, y: r.midY)
            ctx.fill(Path(r.insetBy(dx: 0.8, dy: 0.8)), with: .linearGradient(Gradient(colors: [bg.lightened(by: 0.03).color, bg2.color]), startPoint: r.origin, endPoint: CGPoint(x: r.maxX, y: r.maxY)))
            for corner in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)] {
                var q = ctx
                q.clip(to: Path(r.insetBy(dx: 0.8, dy: 0.8)))
                q.stroke(circle(corner, s * 0.36), with: ink(1), lineWidth: 4)
                q.stroke(circle(corner, s * 0.28), with: ink(0.6), lineWidth: 1.4)
                q.fill(circle(corner, s * 0.13), with: ink(0.85))
            }
            for k in 0..<4 {
                let a = CGFloat(k) * .pi / 2
                let tip = CGPoint(x: c.x + cos(a) * s * 0.34, y: c.y + sin(a) * s * 0.34)
                let petal = Path { p in
                    p.move(to: c)
                    p.addQuadCurve(to: tip, control: CGPoint(x: c.x + cos(a + 0.75) * s * 0.24, y: c.y + sin(a + 0.75) * s * 0.24))
                    p.addQuadCurve(to: c, control: CGPoint(x: c.x + cos(a - 0.75) * s * 0.24, y: c.y + sin(a - 0.75) * s * 0.24))
                }
                ctx.fill(petal, with: ink(0.95))
            }
            ctx.fill(polygon(c, s * 0.085, sides: 4), with: .color(bg.color))
            ctx.stroke(Path(r), with: ink(0.45), lineWidth: 1.4)
        }
    }

    /// Vitral: peças irregulares de vidro separadas por chumbo.
    private func stainedGlass(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let s: CGFloat = 104
        let cols = Int(size.width / s) + 3, rows = Int(size.height / s) + 3
        let nodes = (0..<rows).map { j in (0..<cols).map { i in
            CGPoint(x: (CGFloat(i) - 0.5) * s + rng.value(-30, 30), y: (CGFloat(j) - 0.5) * s + rng.value(-30, 30))
        } }
        let lead = StrokeStyle(lineWidth: 5, lineJoin: .round)
        for j in 0..<rows - 1 { for i in 0..<cols - 1 {
            let a = nodes[j][i], b = nodes[j][i + 1], c = nodes[j + 1][i + 1], d = nodes[j + 1][i]
            for tri in Bool.random(using: &rng) ? [[a, b, c], [a, c, d]] : [[a, b, d], [b, c, d]] {
                let piece = Path { $0.addLines(tri); $0.closeSubpath() }
                let light = bg.mixed(m, Double(rng.value(0.15, 1)))
                ctx.fill(piece, with: .linearGradient(Gradient(colors: [light.color, bg2.color]), startPoint: tri[0], endPoint: tri[2]))
                ctx.stroke(piece, with: .color(bg.lightened(by: -0.12).color), style: lead)
            }
        } }
    }

    /// Labirinto perfeito (um só caminho entre quaisquer dois pontos).
    private func maze(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let s: CGFloat = 26, cols = Int(size.width / s) + 1, rows = Int(size.height / s) + 1
        var visited = Set([0]), stack = [0], open = Set<Int>()
        while let at = stack.last {
            let x = at % cols, y = at / cols
            var next: [Int] = []
            if x > 0 { next.append(at - 1) }; if x < cols - 1 { next.append(at + 1) }
            if y > 0 { next.append(at - cols) }; if y < rows - 1 { next.append(at + cols) }
            guard let to = next.filter({ !visited.contains($0) }).randomElement(using: &rng) else { stack.removeLast(); continue }
            visited.insert(to); stack.append(to)
            open.insert(min(at, to) * 2 + (abs(at - to) == 1 ? 0 : 1)) // par: parede da direita; ímpar: de baixo
        }
        var walls = Path()
        for y in 0..<rows { for x in 0..<cols {
            let id = y * cols + x, right = CGFloat(x + 1) * s, below = CGFloat(y + 1) * s
            if !open.contains(id * 2) { walls.move(to: CGPoint(x: right, y: below - s)); walls.addLine(to: CGPoint(x: right, y: below)) }
            if !open.contains(id * 2 + 1) { walls.move(to: CGPoint(x: right - s, y: below)); walls.addLine(to: CGPoint(x: right, y: below)) }
        } }
        ctx.stroke(walls, with: ink(0.75), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
    }

    private func foliage(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        for _ in 0..<Int(size.width * size.height / 3000) {
            let p = rng.point(in: rect), l = rng.value(26, 64)
            var leaf = ctx
            leaf.translateBy(x: p.x, y: p.y)
            leaf.rotate(by: .radians(rng.value(-2.6, -0.5)))
            let blade = Path { q in
                q.move(to: .zero)
                q.addQuadCurve(to: CGPoint(x: l, y: 0), control: CGPoint(x: l * 0.4, y: -l * 0.42))
                q.addQuadCurve(to: .zero, control: CGPoint(x: l * 0.4, y: l * 0.42))
            }
            let tone = Double(rng.value(0.25, 0.85))
            leaf.fill(blade, with: ink(tone))
            var ribs = Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: l * 0.92, y: 0)) }
            for f in [0.25, 0.45, 0.65] as [CGFloat] { for side in [-1, 1] as [CGFloat] {
                ribs.move(to: CGPoint(x: l * f, y: 0)); ribs.addLine(to: CGPoint(x: l * (f + 0.14), y: side * l * 0.13))
            } }
            leaf.stroke(ribs, with: ink(max(0, tone - 0.4)), lineWidth: 1)
        }
    }
}
