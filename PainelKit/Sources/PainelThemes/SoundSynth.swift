import Foundation
import PainelModel

/// Sons de tecla calculados na app: sem ficheiros nem licenças. Amostras mono entre -1 e 1.
enum SoundSynth {
    static let sampleRate = 44_100.0

    /// `pitch` varia ligeiramente de toque para toque. `mudo` devolve um conjunto vazio.
    static func samples(_ sound: KeySound, pitch: Double = 1, seed: Int = 1) -> [Float] {
        var rng = SeededRandom(seed)
        func noise() -> Double { Double(rng.value(-1, 1)) }
        let raw: [Double] = switch sound {
        case .mudo: []
        case .tique: bandpass(render(0.03) { t in noise() * exp(-t / 0.004) }, 3200 * pitch, q: 2)
        case .madeira: modes(0.09, [(420, 1, 0.018), (1130, 0.45, 0.009)], pitch)
        case .vidro: modes(0.24, [(2100, 1, 0.05), (3370, 0.5, 0.035), (5200, 0.25, 0.02)], pitch)
        case .ceramica: modes(0.13, [(1450, 1, 0.025), (2900, 0.5, 0.014)], pitch)
        case .borracha: sweep(0.07, from: 180 * pitch, to: 110 * pitch, decay: 0.02)
        case .agua: sweep(0.1, from: 480 * pitch, to: 1150 * pitch, decay: 0.035)
        case .metal: modes(0.28, [(760, 1, 0.07), (1710, 0.6, 0.05), (2640, 0.45, 0.04), (4080, 0.25, 0.025)], pitch)
        case .tecido: lowpass(render(0.08) { t in noise() * hump(t, 0.08) }, 900 * pitch)
        case .sopro: bandpass(render(0.13) { t in noise() * hump(t, 0.13) }, 1400 * pitch, q: 1.2)
        case .corda: pluck(0.38, 220 * pitch, noise)
        case .pedra: zip(modes(0.06, [(260, 1, 0.012)], pitch), lowpass(render(0.06) { t in noise() * exp(-t / 0.005) }, 2200)).map { $0 + $1 * 0.9 }
        case .areia: bandpass(render(0.1) { t in rng.value(0, 1) < 0.12 ? noise() * hump(t, 0.1) : 0 }, 3400 * pitch, q: 0.7)
        case .sino: modes(0.45, [(880, 1, 0.13), (1760, 0.45, 0.09), (2640, 0.25, 0.05)], pitch)
        }
        return finish(raw)
    }

    private static func render(_ duration: Double, _ f: (Double) -> Double) -> [Double] {
        (0..<Int(duration * sampleRate)).map { f(Double($0) / sampleRate) }
    }

    /// Modos amortecidos: (frequência, amplitude, tempo de decaimento).
    private static func modes(_ duration: Double, _ list: [(Double, Double, Double)], _ pitch: Double) -> [Double] {
        render(duration) { t in list.reduce(0) { $0 + $1.1 * sin(2 * .pi * $1.0 * pitch * t) * exp(-t / $1.2) } }
    }

    private static func sweep(_ duration: Double, from a: Double, to b: Double, decay: Double) -> [Double] {
        var phase = 0.0
        return render(duration) { t in
            phase += 2 * .pi * (a + (b - a) * t / duration) / sampleRate
            return sin(phase) * exp(-t / decay)
        }
    }

    private static func hump(_ t: Double, _ d: Double) -> Double { pow(sin(.pi * min(1, t / d)), 2) }

    private static func lowpass(_ x: [Double], _ f: Double) -> [Double] {
        let k = 1 - exp(-2 * .pi * f / sampleRate)
        var a = 0.0, b = 0.0
        return x.map { a += k * ($0 - a); b += k * (a - b); return b }
    }

    private static func bandpass(_ x: [Double], _ f: Double, q: Double) -> [Double] {
        let w = 2 * .pi * f / sampleRate, alpha = sin(w) / (2 * q), a0 = 1 + alpha
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        return x.map { v in
            let y = (alpha * v - alpha * x2 + 2 * cos(w) * y1 - (1 - alpha) * y2) / a0
            x2 = x1; x1 = v; y2 = y1; y1 = y
            return y
        }
    }

    /// Corda pinçada (Karplus-Strong).
    private static func pluck(_ duration: Double, _ f: Double, _ noise: () -> Double) -> [Double] {
        var ring = (0..<Int(sampleRate / f)).map { _ in noise() }
        var i = 0
        return render(duration) { t in
            let j = (i + 1) % ring.count, v = ring[i]
            ring[i] = (v + ring[j]) * 0.497
            i = j
            return v * exp(-t / 0.12)
        }
    }

    /// Volume igual entre sons e fim sem estalido.
    private static func finish(_ x: [Double]) -> [Float] {
        guard let peak = x.map(abs).max(), peak > 0 else { return [] }
        let attack = 44, release = min(x.count / 3, 440)
        return x.enumerated().map { i, v in
            let edge = min(1, Double(i) / Double(attack), Double(x.count - 1 - i) / Double(release))
            return Float(v / peak * 0.5 * edge)
        }
    }
}
