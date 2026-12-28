import AVFoundation
import OSLog
import PainelModel
#if os(macOS)
import AppKit
#endif

/// Som ao tocar numa tecla e, no Mac com trackpad Force Touch, um toque háptico. O iPad não vibra.
@MainActor public final class KeyFeedback {
    public static let shared = KeyFeedback()

    private var engine: AVAudioEngine?
    private var players: [AVAudioPlayerNode] = []
    private var buffers: [KeySound: [AVAudioPCMBuffer]] = [:]
    private var next = 0
    private var idle: Task<Void, Never>?
    private let format = AVAudioFormat(standardFormatWithSampleRate: SoundSynth.sampleRate, channels: 1)!
    private let log = Logger(subsystem: "PainelThemes", category: "som")

    /// Chamar no início do toque. Só faz som se o utilizador o ligou.
    public func press(_ t: ResolvedTheme, _ o: ThemeOverrides) {
        if o.soundEnabled { play(t.theme.sound) }
        #if os(macOS)
        if o.hapticsEnabled { haptic(t.theme.haptic) }
        #endif
    }

    private func play(_ sound: KeySound) {
        let options = variants(sound)
        guard let buffer = options.randomElement() else { return }
        do {
            let engine = try running()
            let player = players[next]
            next = (next + 1) % players.count
            player.volume = Float.random(in: 0.84...1)
            player.scheduleBuffer(buffer, at: nil, options: .interrupts)
            player.play()
            // Sem toques durante uns segundos, o áudio pára para não gastar bateria.
            idle?.cancel()
            idle = Task {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { engine.pause() }
            }
        } catch {
            log.error("Som de tecla indisponível: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func running() throws -> AVAudioEngine {
        let engine = self.engine ?? AVAudioEngine()
        if self.engine == nil {
            players = (0..<4).map { _ in AVAudioPlayerNode() }
            for p in players { engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: format) }
            self.engine = engine
        }
        if !engine.isRunning {
            #if os(iOS)
            // `ambient`: respeita o modo silencioso e não interrompe a música.
            try AVAudioSession.sharedInstance().setCategory(.ambient)
            try AVAudioSession.sharedInstance().setActive(true)
            #endif
            try engine.start()
        }
        return engine
    }

    private func variants(_ sound: KeySound) -> [AVAudioPCMBuffer] {
        if let ready = buffers[sound] { return ready }
        let made = [0.97, 0.99, 1.01, 1.03].enumerated().compactMap { i, pitch in buffer(SoundSynth.samples(sound, pitch: pitch, seed: i + 1)) }
        buffers[sound] = made
        return made
    }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return nil }
        b.frameLength = b.frameCapacity
        samples.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        return b
    }

    #if os(macOS)
    private func haptic(_ style: HapticStyle) {
        let pattern: NSHapticFeedbackManager.FeedbackPattern
        switch style {
        case .nenhuma: return
        case .forte, .rigida: pattern = .levelChange
        case .leve, .macia, .media: pattern = .generic
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
    #endif
}
