import SwiftUI
import PainelModel

private let root2 = CGFloat(2).squareRoot()

/// Silhueta de uma tecla. Em widgets a forma é a mesma, com cantos mais contidos para dar espaço ao conteúdo.
public struct TileShape: Shape {
    let shape: KeyShape
    let isWidget: Bool
    public init(_ shape: KeyShape, isWidget: Bool = false) { self.shape = shape; self.isWidget = isWidget }

    public func path(in full: CGRect) -> Path {
        let r = fitted(full)
        let s = min(r.width, r.height)
        guard s > 1 else { return Path() }
        /// Medida relativa ao lado menor, com teto em widgets.
        func size(_ key: CGFloat, _ widget: CGFloat, max cap: CGFloat) -> CGFloat { isWidget ? min(s * widget, cap) : s * key }
        let soft = min(s * 0.05, 7)
        switch shape {
        case .suave: return Path(roundedRect: r, cornerRadius: min(s * 0.17, 20), style: .continuous)
        case .continuo: return Path(roundedRect: r, cornerRadius: corner(s), style: .continuous)
        case .recto: return Path(roundedRect: r, cornerRadius: min(s * 0.025, 3))
        case .capsula, .circulo: return Path(roundedRect: r, cornerRadius: corner(s), style: .circular)
        case .hexagono:
            let x = hexagonCut(r)
            return polygon([top(r, x), top(r, -x), CGPoint(x: r.maxX, y: r.midY), bottom(r, -x), bottom(r, x), CGPoint(x: r.minX, y: r.midY)], radius: soft)
        case .octogono:
            let c = corner(s)
            return polygon([top(r, c), top(r, -c), CGPoint(x: r.maxX, y: r.minY + c), CGPoint(x: r.maxX, y: r.maxY - c),
                            bottom(r, -c), bottom(r, c), CGPoint(x: r.minX, y: r.maxY - c), CGPoint(x: r.minX, y: r.minY + c)], radius: soft * 0.3)
        case .chanfro:
            let c = corner(s)
            return polygon([top(r, c), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY - c), bottom(r, -c),
                            CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY + c)], radius: soft * 0.4)
        case .folha:
            let big = size(0.5, 0.32, max: 64), small = min(s * 0.05, 7)
            return Path(roundedRect: r, cornerRadii: .init(topLeading: big, bottomLeading: small, bottomTrailing: big, topTrailing: small))
        case .arco:
            let top = archRadius(r)
            return Path(roundedRect: r, cornerRadii: .init(topLeading: top, bottomLeading: soft, bottomTrailing: soft, topTrailing: top))
        case .trapezio:
            let x = isWidget ? min(s * 0.09, 20) : r.width * 0.12
            return polygon([top(r, x), top(r, -x), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)], radius: soft * 1.4)
        case .bilhete: return ticket(r, notch: isWidget ? widgetNotch(s) : s * 0.11, corner: soft)
        case .onda: return scallop(r, target: isWidget ? min(s * 0.12, 24) : s * 0.19)
        case .separador: return tab(r, height: size(0.14, 0.08, max: 18), radius: soft * 1.3)
        }
    }

    /// Raio ou corte do canto.
    private func corner(_ s: CGFloat) -> CGFloat {
        switch shape {
        case .continuo: isWidget ? min(s * 0.24, 44) : s * 0.34
        case .capsula: isWidget ? min(s * 0.34, 56) : s * 0.5
        case .circulo: isWidget ? min(s * 0.28, 56) : s * 0.5
        case .octogono: isWidget ? min(s * 0.13, 30) : s * 0.24
        case .chanfro: isWidget ? min(s * 0.16, 38) : s * 0.27
        default: 0
        }
    }
    private func hexagonCut(_ r: CGRect) -> CGFloat { isWidget ? min(min(r.width, r.height) * 0.13, 30) : r.width * 0.23 }
    private func archRadius(_ r: CGRect) -> CGFloat { isWidget ? min(min(r.width, r.height) * 0.4, 72) : min(r.width / 2, r.height * 0.6) }
    private func widgetNotch(_ side: CGFloat) -> CGFloat { min(side * 0.07, 14) }

    /// Distância aos dois lados de um ponto que fica a `margin` da curva de um canto redondo.
    private func cornerInset(_ radius: CGFloat, _ margin: CGFloat) -> CGFloat { radius - max(0, radius - margin) / root2 }

    /// Margem que mantém o conteúdo dentro da forma. `line`: distância da aresta à costura ou linha interior do tema.
    func contentInsets(in full: CGSize, line: CGFloat = 0) -> EdgeInsets {
        let r = fitted(CGRect(origin: .zero, size: full))
        let s = min(r.width, r.height)
        let clearance = line > 0 ? line + (s * 0.06).clamped(4, 10) : 0
        let e = isWidget ? min(s * 0.09, 18) : s * 0.09
        func all(_ v: CGFloat) -> EdgeInsets { EdgeInsets(top: v, leading: v, bottom: v, trailing: v) }
        var i = all(e)
        switch (shape, isWidget) {
        case (.circulo, false): i = all(s * 0.15)
        case (.capsula, false): i = EdgeInsets(top: s * 0.08, leading: s * 0.2, bottom: s * 0.08, trailing: s * 0.2)
        case (.hexagono, false): i = EdgeInsets(top: s * 0.09, leading: r.width * 0.15, bottom: s * 0.09, trailing: r.width * 0.15)
        case (.trapezio, false): i.leading = r.width * 0.12; i.trailing = r.width * 0.12
        case (.arco, false): i.top = s * 0.16; i.leading = s * 0.11; i.trailing = s * 0.11
        case (.onda, false): i = all(s * 0.12)
        case (.bilhete, false): i.leading = s * 0.14; i.trailing = s * 0.14
        case (.bilhete, true): i.leading = widgetNotch(s) + 6; i.trailing = i.leading
        case (.separador, true): i.top += min(s * 0.08, 18)
        case (.separador, false): i.top = s * 0.16; i.bottom = s * 0.08
        case (.octogono, _), (.chanfro, _), (.continuo, _), (.folha, _): i = all(e * 1.25)
        case (.circulo, true), (.capsula, true), (.trapezio, true): i = all(e * 1.5)
        case (.hexagono, true):
            i = all(e * 1.5)
            i.leading = max(i.leading, hexagonCut(r) + 4 + line * 0.7); i.trailing = i.leading
        case (.arco, true): i = all(e * 1.5)
        default: break
        }
        if isWidget {
            // A linha interior repete a forma num retângulo mais pequeno: é o canto dela que conta.
            let inner = s - line * 2
            let atCorner: CGFloat = switch shape {
            case .continuo, .capsula, .circulo: line + cornerInset(corner(inner), 4)
            case .octogono, .chanfro: line + corner(inner) / 2 + 4
            case .arco: line + cornerInset(archRadius(r.insetBy(dx: line, dy: line)), 6)
            default: 0
            }
            let least = max(clearance, atCorner)
            i.top = max(i.top, least); i.leading = max(i.leading, least); i.trailing = max(i.trailing, least)
            i.bottom = max(i.bottom, shape == .arco ? clearance : least)
        }
        // Espaço que a forma ajustada deixa livre à volta.
        i.top += r.minY; i.bottom += full.height - r.maxY; i.leading += r.minX; i.trailing += full.width - r.maxX
        return i
    }

    /// Centro do símbolo de estado, no canto superior direito, com `margin` livre até à aresta e fora do ícone.
    func badgeCenter(in full: CGSize, margin: CGFloat) -> CGPoint {
        let r = fitted(CGRect(origin: .zero, size: full))
        let s = min(r.width, r.height)
        /// Distância ao lado direito quando a aresta recua `cut` ao longo de `height`.
        func slanted(_ cut: CGFloat, height: CGFloat, at y: CGFloat) -> CGFloat { cut * (1 - y / height) + margin * hypot(cut, height) / height }
        var x = max(s * 0.155, margin), y = x
        switch shape {
        case .circulo, .capsula: x = cornerInset(corner(s), margin); y = x
        case .arco: x = cornerInset(archRadius(r), margin); y = x
        case .hexagono: y = max(s * 0.3, margin); x = slanted(hexagonCut(r), height: r.height / 2, at: y)
        case .trapezio: x = slanted(r.width * 0.12, height: r.height, at: y)
        case .continuo, .octogono, .onda: x = max(s * 0.19, margin * 1.35); y = x
        case .bilhete: x = max(s * 0.205, margin)
        case .separador: y = s * 0.14 + margin
        case .suave, .recto, .chanfro, .folha: break
        }
        return CGPoint(x: r.maxX - x, y: r.minY + y)
    }

    /// Círculos, cápsulas e hexágonos têm proporção própria: em células quase quadradas não esticam.
    private func fitted(_ r: CGRect) -> CGRect {
        guard !isWidget, r.width > 1, r.height > 1 else { return r }
        var size = r.size
        switch shape {
        case .circulo where max(r.width, r.height) / min(r.width, r.height) < 1.5:
            size = CGSize(width: min(r.width, r.height), height: min(r.width, r.height))
        case .capsula where r.width < r.height * 1.35 && r.height < r.width * 1.5: size.height = min(r.height, r.width * 0.86)
        case .hexagono where r.height < r.width * 1.5: size.height = min(r.height, r.width * 0.9)
        default: return r
        }
        return CGRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// Ponto na aresta de cima, contado da esquerda ou, se `dx` for negativo, da direita.
    private func top(_ r: CGRect, _ dx: CGFloat) -> CGPoint { CGPoint(x: dx < 0 ? r.maxX + dx : r.minX + dx, y: r.minY) }
    private func bottom(_ r: CGRect, _ dx: CGFloat) -> CGPoint { CGPoint(x: dx < 0 ? r.maxX + dx : r.minX + dx, y: r.maxY) }

    private func polygon(_ pts: [CGPoint], radius: CGFloat) -> Path {
        Path { path in
            let start = CGPoint(x: (pts[0].x + pts[1].x) / 2, y: (pts[0].y + pts[1].y) / 2)
            path.move(to: start)
            for i in 1...pts.count {
                path.addArc(tangent1End: pts[i % pts.count], tangent2End: pts[(i + 1) % pts.count], radius: radius)
            }
            path.closeSubpath()
        }
    }

    private func ticket(_ r: CGRect, notch n: CGFloat, corner c: CGFloat) -> Path {
        Path { q in
            q.move(to: CGPoint(x: r.minX + c, y: r.minY))
            q.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: c)
            q.addArc(center: CGPoint(x: r.maxX, y: r.midY), radius: n, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
            q.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: c)
            q.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: c)
            q.addArc(center: CGPoint(x: r.minX, y: r.midY), radius: n, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
            q.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: c)
            q.closeSubpath()
        }
    }

    /// Rebordo de gomos regulares.
    private func scallop(_ full: CGRect, target: CGFloat) -> Path {
        let depth = target * 0.34
        let r = full.insetBy(dx: depth, dy: depth)
        let nx = max(2, (r.width / target).rounded()), ny = max(2, (r.height / target).rounded())
        return Path { q in
            q.move(to: r.origin)
            func side(_ from: CGPoint, _ to: CGPoint, _ n: CGFloat, _ out: CGVector) {
                for i in 0..<Int(n) {
                    let a = CGFloat(i) / n, b = CGFloat(i + 1) / n
                    let p0 = CGPoint(x: from.x + (to.x - from.x) * a, y: from.y + (to.y - from.y) * a)
                    let p1 = CGPoint(x: from.x + (to.x - from.x) * b, y: from.y + (to.y - from.y) * b)
                    let k = depth * 4 / 3
                    q.addCurve(to: p1, control1: CGPoint(x: p0.x + out.dx * k, y: p0.y + out.dy * k),
                               control2: CGPoint(x: p1.x + out.dx * k, y: p1.y + out.dy * k))
                }
            }
            let tr = CGPoint(x: r.maxX, y: r.minY), br = CGPoint(x: r.maxX, y: r.maxY), bl = CGPoint(x: r.minX, y: r.maxY)
            side(r.origin, tr, nx, CGVector(dx: 0, dy: -1)); side(tr, br, ny, CGVector(dx: 1, dy: 0))
            side(br, bl, nx, CGVector(dx: 0, dy: 1)); side(bl, r.origin, ny, CGVector(dx: -1, dy: 0))
            q.closeSubpath()
        }
    }

    private func tab(_ r: CGRect, height h: CGFloat, radius: CGFloat) -> Path {
        let end = r.minX + min(r.width * 0.46, 150), slope = h * 0.8
        return polygon([CGPoint(x: r.minX, y: r.minY), CGPoint(x: end, y: r.minY), CGPoint(x: end + slope, y: r.minY + h),
                        CGPoint(x: r.maxX, y: r.minY + h), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)], radius: min(radius, h * 0.5))
    }
}
