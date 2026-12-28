import GameController
import Observation
import SwiftUI

/// Escurece o painel, e o próprio ecrã, ao fim de algum tempo sem toques nem teclas.
@MainActor @Observable final class IdleWatch {
    private(set) var isDimmed = false
    @ObservationIgnored weak var screen: UIScreen?
    @ObservationIgnored private var minutes = 0
    @ObservationIgnored private var countdown: Task<Void, Never>?
    /// Brilho a repor; só existe com o ecrã escurecido.
    @ObservationIgnored private var brightness: CGFloat?
    @ObservationIgnored private var keyboards: Task<Void, Never>?

    init() {
        // Um teclado não passa pelos toques, e as teclas de atalho não passam pelo foco.
        keyboards = Task { [weak self] in
            self?.watchKeyboard()
            for await _ in NotificationCenter.default.notifications(named: .GCKeyboardDidConnect).map({ _ in () }) { self?.watchKeyboard() }
        }
    }

    deinit { keyboards?.cancel() }

    /// 0 = nunca escurece. Chamado também quando a app deixa de estar ativa, e repõe logo o brilho.
    func start(after minutes: Int) {
        self.minutes = minutes
        touched()
    }

    func touched() {
        wake()
        countdown?.cancel()
        guard minutes > 0 else { return }
        countdown = Task { [weak self, minutes] in
            repeat {
                try? await Task.sleep(for: .seconds(minutes * 60))
                // Com o VoiceOver ou o Controlo por Manípulos, a falta de toques não quer dizer que ninguém o usa.
            } while !Task.isCancelled && (UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning)
            if !Task.isCancelled { self?.dim() }
        }
    }

    private func dim() {
        isDimmed = true
        guard let screen else { return }
        brightness = screen.brightness
        screen.brightness = min(screen.brightness, 0.1)
    }

    private func wake() {
        if isDimmed { isDimmed = false }
        if let brightness { screen?.brightness = brightness }
        brightness = nil
    }

    private func watchKeyboard() {
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { [weak self] _, _, _, isPressed in
            if isPressed { Task { @MainActor in self?.touched() } }
        }
    }
}

/// O primeiro toque só acorda o painel, para não acionar uma tecla que mal se vê.
struct DimCover: View {
    let wake: () -> Void

    var body: some View {
        Color.black.opacity(0.6)
            .ignoresSafeArea()
            .contentShape(.rect)
            .onTapGesture(perform: wake)
            .accessibilityLabel("Panel dimmed")
            .accessibilityAddTraits([.isButton, .isModal])
            .accessibilityAction(.default, wake)
            .transition(.opacity)
    }
}

/// Avisa de cada toque na janela sem o reter.
struct TouchWatch: UIViewRepresentable {
    let idle: IdleWatch

    func makeUIView(context: Context) -> WatchView { WatchView(idle: idle) }
    func updateUIView(_ view: WatchView, context: Context) {}

    final class WatchView: UIView {
        private let idle: IdleWatch
        private let recognizer = Recognizer()

        init(idle: IdleWatch) {
            self.idle = idle
            super.init(frame: .zero)
            recognizer.touched = idle.touched
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            recognizer.view?.removeGestureRecognizer(recognizer)
            window?.addGestureRecognizer(recognizer)
            if let screen = window?.windowScene?.screen { idle.screen = screen }
        }
    }

    final class Recognizer: UIGestureRecognizer {
        var touched: () -> Void = {}

        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            // Com o painel escuro, este toque já pertence à cobertura e não chega às teclas.
            touched()
            state = .failed
        }
    }
}
