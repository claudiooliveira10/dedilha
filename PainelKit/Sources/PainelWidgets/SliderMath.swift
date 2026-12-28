import PainelModel
import SwiftUI

enum SliderMath {
    /// Nos mostradores redondos conta o ângulo percorrido; nos altos, a subida; nos outros, o percurso horizontal.
    static func level(start: CGPoint, now: CGPoint, from old: Double, size: CGSize, face: WidgetFace) -> Double {
        guard size.width > 0, size.height > 0 else { return old }
        let change: Double
        if face.isDial, size.width <= size.height * 1.7 {
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            func turn(_ p: CGPoint) -> Double { atan2(p.y - c.y, p.x - c.x) / (2 * .pi) }
            var t = turn(now) - turn(start)
            if t > 0.5 { t -= 1 } else if t < -0.5 { t += 1 }
            change = t / 0.75
        } else if case .column = face.layout {
            change = (start.y - now.y) / size.height
        } else {
            change = (now.x - start.x) / size.width
        }
        return min(max(old + change, 0), 1)
    }
}
