import PainelModel
import PainelThemes
import SwiftUI

struct ClockHands: Equatable {
    var hour: Int, minute: Int
    var second: Int?
    var hourAngle: Double { (Double(hour % 12) + Double(minute) / 60) / 12 }
    var minuteAngle: Double { Double(minute) / 60 }
}

/// Onde o mostrador deixa lugar ao texto.
enum FaceLayout {
    /// Texto no centro do desenho.
    case around
    /// Desenho e texto lado a lado, ou por cima dele.
    case picture
    /// Desenho largo por baixo do texto.
    case strip(height: CGFloat)
    /// Desenho estreito e alto ao lado do texto.
    case column
    /// Só texto.
    case none
}

extension WidgetFace {
    var layout: FaceLayout {
        switch self {
        case .anel, .arco, .petalas, .orbita: .around
        case .analogico: .picture
        case .barra: .strip(height: 0.13)
        case .palavras: .strip(height: 0.03)
        case .regua: .strip(height: 0.26)
        case .blocos: .strip(height: 0.36)
        case .onda: .strip(height: 0.3)
        case .nivel, .ampulheta: .column
        case .digital: .none
        }
    }

    /// Mostradores redondos regulam-se a rodar; os outros a deslizar.
    var isDial: Bool { switch layout { case .around, .picture: true; default: false } }
}

/// Desenho de um valor de 0 a 1, ou das horas, no estilo do tema. Nunca é a única forma de ler o valor.
struct FaceArt: View {
    let face: WidgetFace
    let value: Double
    var countsDown = false
    var hands: ClockHands?
    @Environment(\.keyInk) private var ink

    var body: some View {
        Canvas { context, size in
            FacePainter(context: context, size: size, v: min(max(value, 0), 1), countsDown: countsDown, hands: hands, ink: ink).draw(face)
        }
        .accessibilityHidden(true)
    }
}

private struct FacePainter {
    let context: GraphicsContext
    let size: CGSize
    let v: Double
    let countsDown: Bool
    let hands: ClockHands?
    let ink: KeyInk

    var side: CGFloat { min(size.width, size.height) }
    var center: CGPoint { CGPoint(x: size.width / 2, y: size.height / 2) }
    var full: CGRect { CGRect(origin: .zero, size: size) }
    var track: GraphicsContext.Shading { .color(ink.track) }
    var accent: GraphicsContext.Shading { .color(ink.accent) }
    var primary: GraphicsContext.Shading { .color(ink.primary) }

    func draw(_ face: WidgetFace) {
        guard side > 2 else { return }
        switch face {
        case .anel: ring()
        case .arco: arc()
        case .petalas: petals()
        case .orbita: orbit()
        case .analogico: hands == nil ? needle() : clock()
        case .barra: bar()
        case .palavras: underline()
        case .regua: ruler()
        case .blocos: blocks()
        case .onda: wave()
        case .nivel: tank()
        case .ampulheta: hourglass()
        case .digital: break
        }
    }

    /// Ponto a `turn` voltas (0 = em cima, no sentido dos ponteiros).
    func point(_ turn: Double, _ radius: CGFloat) -> CGPoint {
        let a = (turn - 0.25) * 2 * .pi
        return CGPoint(x: center.x + cos(a) * radius, y: center.y + sin(a) * radius)
    }

    func sweep(_ from: Double, _ to: Double, _ radius: CGFloat) -> Path {
        Path { $0.addArc(center: center, radius: radius, startAngle: .degrees(from * 360 - 90), endAngle: .degrees(to * 360 - 90), clockwise: false) }
    }

    func line(_ a: CGPoint, _ b: CGPoint) -> Path { Path { $0.move(to: a); $0.addLine(to: b) } }

    func round(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round) }

    // MARK: Redondos

    func ring() {
        let w = side * 0.085, r = side / 2 - w / 2
        context.stroke(sweep(0, 1, r), with: track, lineWidth: w)
        if v > 0 { context.stroke(sweep(0, v, r), with: accent, style: round(w)) }
    }

    /// Meio mostrador com escala, aberto em baixo.
    func arc() {
        let w = side * 0.12, r = side / 2 - w / 2, from = -0.32, length = 0.64
        context.stroke(sweep(from, from + length, r), with: track, lineWidth: w)
        if v > 0 { context.stroke(sweep(from, from + length * v, r), with: accent, lineWidth: w) }
        for i in 0...10 {
            let t = from + length * Double(i) / 10
            context.stroke(line(point(t, r - w * 0.85), point(t, r - w * 1.15)), with: .color(ink.secondary), lineWidth: max(1, side * 0.01))
        }
    }

    func petals() {
        let outer = side / 2, inner = outer * 0.64, w = outer * 0.24
        for i in 0..<12 {
            let turn = (Double(i) + 0.5) / 12, part = min(max(v * 12 - Double(i), 0), 1)
            let a = point(turn, inner + w / 2), b = point(turn, outer - w / 2)
            context.stroke(line(a, b), with: track, style: round(w))
            if part > 0.02 {
                let end = CGPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
                context.stroke(line(a, end), with: accent, style: round(w * (part < 1 ? 0.7 : 1)))
            }
        }
    }

    func orbit() {
        let dot = side * 0.075, r = side / 2 - dot
        context.stroke(sweep(0, 1, r), with: track, lineWidth: max(1, side * 0.012))
        func planet(_ turn: Double, _ radius: CGFloat, _ size: CGFloat, _ color: GraphicsContext.Shading) {
            let p = point(turn, radius)
            context.fill(Path(ellipseIn: CGRect(x: p.x - size, y: p.y - size, width: size * 2, height: size * 2)), with: color)
        }
        if let hands {
            let inner = r * 0.76
            context.stroke(sweep(0, 1, inner), with: track, style: StrokeStyle(lineWidth: max(1, side * 0.012), dash: [side * 0.02, side * 0.03]))
            planet(hands.hourAngle, inner, dot * 0.8, primary)
            planet(hands.minuteAngle, r, dot, accent)
        } else {
            if v > 0 { context.stroke(sweep(0, v, r), with: accent, style: round(side * 0.025)) }
            planet(v, r, dot, accent)
        }
    }

    func ticks(_ count: Int, from: Double = 0, length: Double = 1) {
        for i in 0..<count {
            let t = from + length * Double(i) / Double(length == 1 ? count : count - 1), major = i.isMultiple(of: 3)
            context.stroke(line(point(t, side * 0.48), point(t, side * (major ? 0.4 : 0.43))), with: .color(ink.secondary), style: round(side * (major ? 0.022 : 0.012)))
        }
    }

    func clock() {
        guard let hands else { return }
        ticks(12)
        context.stroke(line(point(hands.hourAngle + 0.5, side * 0.05), point(hands.hourAngle, side * 0.25)), with: primary, style: round(side * 0.05))
        context.stroke(line(point(hands.minuteAngle + 0.5, side * 0.05), point(hands.minuteAngle, side * 0.38)), with: primary, style: round(side * 0.032))
        if let s = hands.second {
            let t = Double(s) / 60
            context.stroke(line(point(t + 0.5, side * 0.09), point(t, side * 0.42)), with: accent, style: round(max(1, side * 0.014)))
        }
        hub()
    }

    func needle() {
        let from = -0.375, length = 0.75, t = from + length * v
        ticks(13, from: from, length: length)
        context.stroke(sweep(from, from + length, side * 0.34), with: track, lineWidth: side * 0.03)
        if v > 0 { context.stroke(sweep(from, t, side * 0.34), with: accent, lineWidth: side * 0.03) }
        context.stroke(line(point(t + 0.5, side * 0.07), point(t, side * 0.36)), with: primary, style: round(side * 0.035))
        hub()
    }

    func hub() {
        let r = side * 0.045
        context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)), with: accent)
    }

    // MARK: Largos

    func bar() {
        let radius = size.height * 0.3
        context.fill(Path(roundedRect: full, cornerRadius: radius), with: track)
        var clipped = context
        clipped.clip(to: Path(roundedRect: full, cornerRadius: radius))
        clipped.fill(Path(CGRect(x: 0, y: 0, width: size.width * v, height: size.height)), with: accent)
    }

    func underline() {
        let y = size.height / 2, w = max(2, min(size.height, 5))
        context.stroke(line(CGPoint(x: 0, y: y), CGPoint(x: size.width, y: y)), with: track, lineWidth: w)
        context.stroke(line(CGPoint(x: 0, y: y), CGPoint(x: size.width * v, y: y)), with: accent, lineWidth: w)
    }

    func ruler() {
        let steps = size.width < 140 ? 20 : 50, w = max(1, min(size.width / CGFloat(steps) * 0.3, 2.5)), pointer = min(size.height * 0.3, 14)
        let span = size.width - pointer, x0 = pointer / 2
        for i in 0...steps {
            let t = Double(i) / Double(steps), x = x0 + span * t
            let h = (size.height - pointer) * (i.isMultiple(of: 10) ? 1 : i.isMultiple(of: 5) ? 0.72 : 0.45)
            context.stroke(line(CGPoint(x: x, y: size.height), CGPoint(x: x, y: size.height - h)), with: t <= v + 0.0001 ? accent : .color(ink.secondary.opacity(0.55)), lineWidth: w)
        }
        let x = x0 + span * v
        context.fill(Path { p in
            p.move(to: CGPoint(x: x, y: pointer)); p.addLine(to: CGPoint(x: x - pointer / 2, y: 0)); p.addLine(to: CGPoint(x: x + pointer / 2, y: 0)); p.closeSubpath()
        }, with: accent)
    }

    func blocks() {
        let rows = size.height < 34 ? 2 : 3, gap = max(2, side * 0.07)
        let cell = (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
        let columns = max(3, Int((size.width + gap) / (cell + gap)))
        let w = (size.width - gap * CGFloat(columns - 1)) / CGFloat(columns), lit = v * Double(rows * columns)
        for i in 0..<(rows * columns) {
            let r = CGRect(x: CGFloat(i / rows) * (w + gap), y: size.height - cell - CGFloat(i % rows) * (cell + gap), width: w, height: cell)
            let shape = Path(roundedRect: r, cornerRadius: cell * 0.16)
            if Double(i) + 0.5 <= lit { context.fill(shape, with: accent) } else { context.stroke(shape, with: .color(ink.secondary.opacity(0.6)), lineWidth: 1) }
        }
    }

    func wave() {
        let step = max(5, size.width / 34), w = step * 0.5, count = Int(size.width / step)
        for i in 0..<count {
            let t = (Double(i) + 0.5) / Double(count)
            let height = 0.3 + 0.7 * abs(sin(t * 9.4) * cos(t * 4.1 + 0.6))
            let x = size.width * t, h = max(w, size.height * height)
            context.stroke(line(CGPoint(x: x, y: (size.height - h + w) / 2), CGPoint(x: x, y: (size.height + h - w) / 2)), with: t <= v ? accent : track, style: round(w))
        }
    }

    // MARK: Altos

    func tank() {
        let line = max(1.5, side * 0.04), r = full.insetBy(dx: line / 2, dy: line / 2)
        let shape = Path(roundedRect: r, cornerRadius: min(side * 0.3, 18))
        var inside = context
        inside.clip(to: Path(roundedRect: r.insetBy(dx: line * 1.4, dy: line * 1.4), cornerRadius: min(side * 0.24, 14)))
        let top = size.height * (1 - v), swell = v > 0 && v < 1 ? min(side * 0.07, 6) : 0
        if v > 0 {
            inside.fill(Path { p in
                p.move(to: CGPoint(x: 0, y: size.height))
                for i in 0...24 {
                    let t = Double(i) / 24
                    p.addLine(to: CGPoint(x: size.width * t, y: top + sin(t * 2 * .pi) * swell))
                }
                p.addLine(to: CGPoint(x: size.width, y: size.height)); p.closeSubpath()
            }, with: accent)
        }
        context.stroke(shape, with: .color(ink.secondary), lineWidth: line)
    }

    func hourglass() {
        let w = min(size.width, size.height * 0.62), h = min(size.height, w * 1.62), cap = h * 0.05
        let box = CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
        let glass = box.insetBy(dx: w * 0.08, dy: cap), neck = w * 0.035, mid = box.midY
        let outline = Path { p in
            p.move(to: glass.origin); p.addLine(to: CGPoint(x: glass.maxX, y: glass.minY))
            p.addQuadCurve(to: CGPoint(x: glass.midX + neck, y: mid), control: CGPoint(x: glass.maxX, y: mid - h * 0.14))
            p.addQuadCurve(to: CGPoint(x: glass.maxX, y: glass.maxY), control: CGPoint(x: glass.maxX, y: mid + h * 0.14))
            p.addLine(to: CGPoint(x: glass.minX, y: glass.maxY))
            p.addQuadCurve(to: CGPoint(x: glass.midX - neck, y: mid), control: CGPoint(x: glass.minX, y: mid + h * 0.14))
            p.addQuadCurve(to: glass.origin, control: CGPoint(x: glass.minX, y: mid - h * 0.14))
            p.closeSubpath()
        }
        var sand = context
        sand.clip(to: outline)
        // A contar para trás, o valor é a areia que falta cair; nos outros casos, a que já caiu.
        let above = countsDown ? v : 1 - v, half = glass.height / 2
        sand.fill(Path(CGRect(x: glass.minX, y: mid - half * 0.88 * above, width: glass.width, height: half * 0.88 * above)), with: accent)
        let fallen = half * 0.8 * (1 - above)
        sand.fill(Path { p in
            p.move(to: CGPoint(x: glass.minX, y: glass.maxY)); p.addLine(to: CGPoint(x: glass.minX, y: glass.maxY - fallen * 0.7))
            p.addQuadCurve(to: CGPoint(x: glass.maxX, y: glass.maxY - fallen * 0.7), control: CGPoint(x: glass.midX, y: glass.maxY - fallen * 1.3))
            p.addLine(to: CGPoint(x: glass.maxX, y: glass.maxY)); p.closeSubpath()
        }, with: accent)
        context.stroke(outline, with: .color(ink.secondary), style: StrokeStyle(lineWidth: max(1, w * 0.035), lineJoin: .round))
        for y in [box.minY, box.maxY - cap] { context.fill(Path(roundedRect: CGRect(x: box.minX, y: y, width: w, height: cap), cornerRadius: cap / 2), with: primary) }
    }
}
