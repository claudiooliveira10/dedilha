import PainelModel
import SwiftUI

/// Motivos dos temas por assunto. Desenhos próprios e genéricos: sem marcas, personagens nem código de terceiros.
extension PatternPainter {
    /// Linhas de código abstratas: barras com avanço, ou papel contínuo com furos.
    func code(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let isPaper = theme.theme.material == .tinta, row: CGFloat = isPaper ? 30 : 22
        var indent = 0
        for (i, y) in stride(from: CGFloat(10), to: size.height, by: row).enumerated() {
            if isPaper, i % 2 == 0 { ctx.fill(Path(CGRect(x: 34, y: y - 10, width: size.width - 68, height: row)), with: ink(0.45)) }
            if isPaper {
                for x in [16, size.width - 16] { ctx.fill(circle(CGPoint(x: x, y: y + 5), 5), with: ink(0.9)) }
                continue
            }
            ctx.fill(Path(roundedRect: CGRect(x: 12, y: y + 1, width: 12, height: 5), cornerRadius: 2.5), with: ink(0.35))
            indent = min(max(indent + Int(rng.value(-1.6, 1.99)), 0), 4)
            var x = 44 + CGFloat(indent) * 26
            let end = size.width * rng.value(0.25, 0.95)
            guard rng.value(0, 1) > 0.12 else { continue }
            while x < end {
                let w = rng.value(18, 86), pick = rng.value(0, 1)
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: 7), cornerRadius: 3.5),
                         with: pick < 0.2 ? .color(limited(theme.base.accent).color) : ink(pick < 0.6 ? 0.45 : 0.85))
                x += w + 9
            }
        }
    }

    /// Pistas de circuito com cantos a 45 graus, ilhas e chips; em cerâmica, os furos de uma placa de ensaio.
    func circuit(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        if theme.theme.material == .ceramica {
            var holes = Path(), rails = Path()
            cells(18, 18) { c, _, j in
                if j % 8 == 0 { rails.addRect(CGRect(x: c.x, y: c.y, width: 18, height: 1.6)) } else { holes.addRoundedRect(in: CGRect(x: c.x + 6, y: c.y + 6, width: 6, height: 6), cornerSize: CGSize(width: 1.5, height: 1.5)) }
            }
            ctx.fill(holes, with: ink(0.7))
            ctx.fill(rails, with: .color(limited(theme.base.accent).color))
            return
        }
        let step: CGFloat = 20
        var traces = Path(), pads: [CGPoint] = []
        for _ in 0..<Int(size.width * size.height / 7000) {
            var p = CGPoint(x: (rng.value(0, size.width) / step).rounded() * step, y: (rng.value(0, size.height) / step).rounded() * step)
            pads.append(p); traces.move(to: p)
            var turn = Int(rng.value(0, 7.99))
            for _ in 0..<3 {
                let a = CGFloat(turn) * .pi / 4, n = rng.value(2, 6).rounded() * step
                p = CGPoint(x: p.x + cos(a).rounded() * n, y: p.y + sin(a).rounded() * n)
                traces.addLine(to: p); turn += rng.value(0, 1) < 0.5 ? 1 : 7
            }
            pads.append(p)
        }
        ctx.stroke(traces, with: ink(0.7), style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
        for p in pads {
            ctx.fill(circle(p, 5.5), with: .color(limited(theme.base.accent).color)); ctx.fill(circle(p, 2.2), with: .color(bg.color))
        }
        for _ in 0..<max(2, Int(size.width * size.height / 90000)) {
            let c = rng.point(in: rect), chip = CGRect(x: c.x - 34, y: c.y - 26, width: 68, height: 52)
            for k in 0..<5 { for y in [chip.minY - 7, chip.maxY] { ctx.fill(Path(CGRect(x: chip.minX + 7 + CGFloat(k) * 12, y: y, width: 5, height: 7)), with: ink(0.9)) } }
            ctx.fill(Path(roundedRect: chip, cornerRadius: 4), with: .color(bg.color)); ctx.stroke(Path(roundedRect: chip, cornerRadius: 4), with: ink(1), lineWidth: 1.6)
        }
    }

    /// Paisagem de blocos com nuvens (de dia) ou estrelas (de noite); em pedra, paredes de tijolo com fendas.
    func pixels(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let s: CGFloat = 14
        if theme.theme.material == .pedra {
            cells(s * 4, s * 2, stagger: true) { c, _, _ in
                let v = Double(rng.value(0.1, 0.7)), brick = CGRect(x: c.x + 1.5, y: c.y + 1.5, width: s * 4 - 3, height: s * 2 - 3)
                ctx.fill(Path(brick), with: ink(v))
                ctx.fill(Path(CGRect(x: brick.minX, y: brick.minY, width: brick.width, height: 3)), with: ink(min(1, v + 0.3)))
                if v > 0.6 { ctx.fill(Path(CGRect(x: c.x + s, y: c.y + s, width: 6, height: 6)), with: .color(bg.color)) }
            }
            return
        }
        func block(_ x: Int, _ y: Int, _ shade: GraphicsContext.Shading) { ctx.fill(Path(CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s + 0.5, height: s + 0.5)), with: shade) }
        let cols = Int(size.width / s) + 1, rows = Int(size.height / s) + 1, isNight = theme.backgroundScheme == .dark
        for _ in 0..<(isNight ? cols : cols / 6) {
            let x = Int(rng.value(0, CGFloat(cols))), y = Int(rng.value(0, CGFloat(rows) * 0.6))
            if isNight { ctx.fill(Path(CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: 4, height: 4)), with: ink(1)) } else {
                for k in 0..<7 { block(x + k, y, ink(0.45)); if (1...5).contains(k) { block(x + k, y - 1, ink(0.3)) } }
            }
        }
        for (layer, tone) in [(0.42, 0.45), (0.22, 0.95)] {
            var top = Double(rows) * (1 - layer)
            for x in 0..<cols {
                if x % 3 == 0 { top = min(max(top + Double(Int(rng.value(-2.9, 2.9))), Double(rows) * (1 - layer * 1.35)), Double(rows) - 2) }
                for y in max(0, Int(top))...rows { block(x, y, y == Int(top) && tone > 0.9 ? .color(limited(theme.base.accent).color) : ink(tone)) }
            }
        }
    }

    /// Dados espalhados; em papel (tinta), um mapa de casas hexagonais com um trilho.
    func dice(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        if theme.theme.material == .tinta {
            let r: CGFloat = 36, dx = r * 1.732
            cells(dx, r * 1.5, stagger: true) { c, _, _ in
                let v = rng.value(0, 1), cell = polygon(c, r, sides: 6, turn: .pi / 6)
                if v < 0.3 { ctx.fill(cell, with: ink(0.35)) }
                ctx.stroke(cell, with: ink(0.6), lineWidth: 1)
                if v < 0.12 { ctx.stroke(Path { $0.addLines([CGPoint(x: c.x - 14, y: c.y + 8), CGPoint(x: c.x - 4, y: c.y - 10), CGPoint(x: c.x + 3, y: c.y + 2), CGPoint(x: c.x + 8, y: c.y - 6), CGPoint(x: c.x + 15, y: c.y + 8)]) }, with: ink(1), lineWidth: 2) }
            }
            let trail = Path { p in
                p.move(to: CGPoint(x: 0, y: size.height * 0.7))
                p.addCurve(to: CGPoint(x: size.width, y: size.height * 0.25), control1: CGPoint(x: size.width * 0.35, y: size.height * 0.2), control2: CGPoint(x: size.width * 0.6, y: size.height * 1.05))
            }
            ctx.stroke(trail, with: .color(limited(theme.base.accent).color), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [12, 11]))
            return
        }
        let spots: [[(CGFloat, CGFloat)]] = [[(0, 0)], [(-1, -1), (1, 1)], [(-1, -1), (0, 0), (1, 1)], [(-1, -1), (1, -1), (-1, 1), (1, 1)],
                                             [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)], [(-1, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (1, 1)]]
        cells(112, 100, stagger: true) { c, _, _ in
            let s = rng.value(20, 31)
            var die = ctx
            die.translateBy(x: c.x + rng.value(-14, 14), y: c.y + rng.value(-12, 12)); die.rotate(by: .radians(rng.value(0, 6.28)))
            let face = Path(roundedRect: CGRect(x: -s, y: -s, width: s * 2, height: s * 2), cornerRadius: s * 0.34)
            die.fill(face, with: ink(0.5)); die.stroke(face, with: ink(0.95), lineWidth: 1.6)
            for (x, y) in spots[Int(rng.value(0, 5.99))] { die.fill(circle(CGPoint(x: x * s * 0.5, y: y * s * 0.5), s * 0.15), with: .color(bg.color)) }
        }
    }

    /// Luz indireta atrás da secretária: tubos difusos com as duas cores do tema.
    func lights(_ ctx: GraphicsContext) {
        let accent = limited(theme.base.accent), long = max(size.width, size.height)
        var haze = ctx
        haze.addFilter(.blur(radius: long * 0.06))
        haze.fill(Path(CGRect(x: -40, y: -40, width: size.width * 0.16 + 40, height: size.height + 80)), with: .color(accent.color))
        haze.fill(Path(CGRect(x: size.width * 0.86, y: -40, width: size.width * 0.2, height: size.height + 80)), with: ink(1))
        haze.fill(Path(CGRect(x: 0, y: size.height * 0.93, width: size.width, height: size.height * 0.12)), with: .color(accent.mixed(m, 0.5).color))
        for (k, x) in [0.05, 0.11, 0.89, 0.95].enumerated() {
            let tube = CGRect(x: size.width * x - 2.5, y: size.height * 0.08, width: 5, height: size.height * (k % 2 == 0 ? 0.84 : 0.6))
            ctx.fill(Path(roundedRect: tube, cornerRadius: 2.5), with: k < 2 ? .color(accent.color) : ink(1))
        }
    }

    /// Composição geométrica repetida, como o forro de uma caixa: meias luas, barras e pontos.
    func emblem(_ ctx: GraphicsContext, _ rng: inout SeededRandom) {
        let s: CGFloat = 64
        cells(s, s) { c, i, j in
            let box = CGRect(x: c.x, y: c.y, width: s, height: s), turn = Int(rng.value(0, 3.99))
            if (i + j) % 2 == 0 { ctx.fill(Path(box), with: ink(0.18)) }
            var part = ctx
            part.translateBy(x: box.midX, y: box.midY); part.rotate(by: .degrees(Double(turn) * 90))
            switch Int(rng.value(0, 3.99)) {
            case 0: part.fill(Path { $0.addArc(center: CGPoint(x: 0, y: s / 2), radius: s / 2, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false); $0.closeSubpath() }, with: ink(0.6))
            case 1: for k in 0..<3 { part.fill(Path(CGRect(x: -s / 2, y: -s / 2 + 6 + CGFloat(k) * 20, width: s, height: 9)), with: ink(0.45)) }
            case 2: part.fill(Path { $0.move(to: CGPoint(x: -s / 2, y: -s / 2)); $0.addArc(center: CGPoint(x: -s / 2, y: -s / 2), radius: s, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false); $0.closeSubpath() }, with: ink(0.8))
            default: part.fill(circle(.zero, s * 0.2), with: .color(limited(theme.base.accent).color))
            }
        }
    }
}
