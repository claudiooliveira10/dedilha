import SwiftUI
import PainelModel

/// Aspeto e resposta de uma tecla do painel. A etiqueta recebe a letra e a cor do tema;
/// para ícones e texto secundário, ler `@Environment(\.keyInk)`, que muda com o estado (ligada, premida, invertida).
public struct KeyButtonStyle: ButtonStyle {
    let tint: String?, isOn: Bool, status: KeyStatus
    public init(tint: String?, isOn: Bool, status: KeyStatus) { self.tint = tint; self.isOn = isOn; self.status = status }

    public func makeBody(configuration: Configuration) -> some View {
        KeyBody(label: configuration.label, isPressed: configuration.isPressed, tint: tint, isOn: isOn, status: status)
    }
}

struct KeyBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let tint: String?
    let isOn: Bool
    let status: KeyStatus

    @Environment(\.panelTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var seed = Int.random(in: 0..<12)
    @State private var presses = 0

    private var motion: PressMotion { theme.theme.motion }
    private var moves: Bool { isPressed && !reduceMotion }

    var body: some View {
        GeometryReader { key(size: $0.size) }
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(Rectangle())
            .animation(isPressed ? .easeOut(duration: 0.05) : release, value: isPressed)
            .onChange(of: isPressed) { if isPressed { presses += 1 } }
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityValue(status.spoken)
    }

    private func key(size: CGSize) -> some View {
        let idle = theme.colors(tint: tint, isOn: isOn), colors = current(idle)
        let shape = TileShape(theme.theme.shape), metrics = TileMetrics(theme.theme.depth, size: size)
        let face = metrics.face(in: size), insets = shape.contentInsets(in: face.size)
        let sinks = moves && motion == .afunda
        let side = min(size.width, size.height), mark = (side * 0.15).clamped(11, 22)

        return ZStack {
            TileBase(theme: theme, colors: idle, isWidget: false).equatable()
                .opacity(sinks && theme.theme.depth != .extrusao && theme.theme.depth != .sombra_dura ? 0.35 : 1)
            ZStack {
                TileFace(theme: theme, colors: colors, isWidget: false, seed: seed).equatable()
                PressLight(shape: shape, colors: colors, face: face, motion: motion, isPressed: isPressed, presses: reduceMotion ? 0 : presses)
                label
                    .font(theme.font(.callout))
                    .foregroundStyle(colors.text.color, colors.text2.color, colors.accent.color)
                    .environment(\.keyInk, colors.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(insets)
                    .frame(width: face.width, height: face.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(x: moves && motion == .desliza ? metrics.unit * 0.9 : 0)
                // Meio símbolo, mais o contorno de tecla premida. Fica fora do deslizar, que o poria em cima desse contorno.
                StatusMark(isOn: isOn, status: status, colors: colors, size: mark)
                    .position(shape.badgeCenter(in: face.size, margin: mark * 0.55 + PressLight.rim(motion, side) + 1))
            }
            .offset(sinks ? metrics.travel : .zero)
        }
        .modifier(PressTransform(motion: motion, isOn: moves))
    }

    private var release: Animation {
        motion == .salta && !reduceMotion ? .spring(duration: 0.18, bounce: 0.5) : .easeOut(duration: 0.16)
    }

    private func current(_ idle: KeyColors) -> KeyColors {
        guard isPressed else { return idle }
        switch motion {
        case .inverte: return idle.inverted
        case .acende: return idle.lit
        default: return idle
        }
    }
}

/// Transformações da tecla inteira ao premir; com Reduzir Movimento nunca são aplicadas.
private struct PressTransform: ViewModifier {
    let motion: PressMotion
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: scale.width, y: scale.height, anchor: motion == .achata ? .bottom : .center)
            .rotationEffect(.degrees(isOn && motion == .carimba ? -1.5 : 0))
            .rotation3DEffect(.degrees(isOn && motion == .inclina ? 12 : 0), axis: (x: 0.6, y: -1, z: 0), perspective: 0.6)
    }

    private var scale: CGSize {
        guard isOn else { return CGSize(width: 1, height: 1) }
        return switch motion {
        case .encolhe: CGSize(width: 0.93, height: 0.93)
        case .achata: CGSize(width: 1.02, height: 0.9)
        case .salta: CGSize(width: 0.9, height: 0.9)
        case .carimba: CGSize(width: 1.05, height: 1.05)
        default: CGSize(width: 1, height: 1)
        }
    }
}

/// Resposta luminosa ao toque: igual em todos os temas na clareza, própria em `respira`, `acende` e `ondula`.
private struct PressLight: View {
    let shape: TileShape
    let colors: KeyColors
    let face: CGRect
    let motion: PressMotion
    let isPressed: Bool
    let presses: Int

    /// Largura do traço ao premir; a metade de fora fica recortada.
    static func outline(_ side: CGFloat) -> CGFloat { max(4, side * 0.05) }
    /// Parte visível do contorno, já com o halo de `respira` e `acende`.
    static func rim(_ motion: PressMotion, _ side: CGFloat) -> CGFloat { motion == .respira || motion == .acende ? side * 0.05 : outline(side) / 2 }

    var body: some View {
        let side = min(face.width, face.height)
        ZStack {
            if motion != .inverte {
                // `lo` numa tecla clara e `hi` numa escura: visível e dentro do intervalo legível.
                shape.fill((colors.isDark ? colors.hi : colors.lo).color).opacity(isPressed ? 0.55 : 0)
                shape.stroke(colors.accent.color, lineWidth: Self.outline(side)).opacity(isPressed ? 1 : 0)
            }
            if motion == .respira || motion == .acende {
                shape.stroke(colors.accent.color, lineWidth: side * 0.1).blur(radius: side * 0.05).opacity(isPressed ? 0.8 : 0)
            }
            if motion == .ondula {
                Circle().stroke(colors.accent.color, lineWidth: 3)
                    .frame(width: side, height: side)
                    .keyframeAnimator(initialValue: Ripple(), trigger: presses) { ring, r in
                        ring.scaleEffect(r.scale).opacity(presses == 0 ? 0 : r.opacity)
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) { MoveKeyframe(0.15); CubicKeyframe(1.5, duration: 0.35) }
                        KeyframeTrack(\.opacity) { MoveKeyframe(0.8); LinearKeyframe(0, duration: 0.35) }
                    }
            }
        }
        .frame(width: face.width, height: face.height)
        .clipShape(shape)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Ripple { var scale: CGFloat = 0.15; var opacity = 0.0 }
}

/// Símbolo do estado: distingue ligado, a decorrer, feito, aviso e erro sem depender da cor.
private struct StatusMark: View {
    let isOn: Bool
    let status: KeyStatus
    let colors: KeyColors
    let size: CGFloat

    var body: some View {
        if let (name, color) = mark {
            Image(systemName: name)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(color.color)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
        }
    }

    private var mark: (String, RGB)? {
        switch status {
        case .running: ("hourglass", colors.text)
        case .done: ("checkmark.circle.fill", colors.ok)
        case .warning: ("exclamationmark.triangle.fill", colors.warning)
        case .failed: ("xmark.octagon.fill", colors.error)
        case .normal: isOn ? ("largecircle.fill.circle", colors.text) : nil
        }
    }
}

extension KeyStatus {
    var spoken: String {
        switch self {
        case .normal: ""
        case .running: String(localized: "status.running", defaultValue: "Running", bundle: .module)
        case .done: String(localized: "status.done", defaultValue: "Done", bundle: .module)
        case .warning: String(localized: "status.warning", defaultValue: "Needs attention", bundle: .module)
        case .failed: String(localized: "status.failed", defaultValue: "Failed", bundle: .module)
        }
    }
}

/// Superfície de um widget: o material do tema, a margem segura da forma, a letra e as cores (`\.keyInk`).
public struct TileSurface: ViewModifier {
    let tint: String?
    @Environment(\.panelTheme) private var theme
    @State private var seed = Int.random(in: 0..<12)
    public init(tint: String? = nil) { self.tint = tint }

    public func body(content: Content) -> some View {
        GeometryReader { surface(content, size: $0.size) }
    }

    private func surface(_ content: Content, size: CGSize) -> some View {
        let colors = theme.colors(tint: tint, isOn: false)
        let metrics = TileMetrics(theme.theme.depth, size: size), face = metrics.face(in: size)
        let insets = TileShape(theme.theme.shape, isWidget: true).contentInsets(in: face.size, line: theme.theme.innerLine * metrics.unit)
        return content
            .font(theme.font(.body))
            .foregroundStyle(colors.text.color, colors.text2.color, colors.accent.color)
            .environment(\.keyInk, colors.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(insets)
            .padding(.trailing, size.width - face.width)
            .padding(.bottom, size.height - face.height)
            .background {
                ZStack {
                    TileBase(theme: theme, colors: colors, isWidget: true).equatable()
                    TileFace(theme: theme, colors: colors, isWidget: true, seed: seed).equatable()
                }
            }
    }
}
