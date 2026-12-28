import AVFoundation
import PainelLink
import PainelThemes
import SwiftUI

/// Ligar um Mac: ler o código QR ou comparar seis algarismos. Precisa de uma navegação à volta.
struct PairingView: View {
    private enum Step: Equatable { case choose, scan, digits, finished }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.choose
    /// O método com que se tentou, para "Tentar de novo" lá voltar.
    @State private var attempt = Step.scan

    private var client: PadClient { model.link.client }

    var body: some View {
        Group {
            if let pairing = client.pairing { progress(pairing) } else {
                switch step {
                case .choose: choose
                case .scan: ScanStep(found: { attempt = .scan; client.pair(qr: $0) }, useDigits: { step = .digits })
                case .digits: DigitsStep(client: client) { attempt = .digits; client.pairWithCode($0) }
                case .finished: finished
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Connect a Mac")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { if client.pairing != nil { client.cancelPairing() } }
        .onChange(of: client.pairing) { old, new in
            // `nil` sem ter sido cancelado aqui: o Mac aceitou.
            if old != nil, new == nil, step == attempt { step = .finished }
        }
    }

    // MARK: Passos

    private var choose: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 14) {
                    instruction(1, "Install \(AppModel.name) on the Mac (it’s free) and open it.")
                    instruction(2, "There, choose to pair an iPad.")
                    instruction(3, "Come back here and choose how to connect.")
                }
                VStack(spacing: 12) {
                    Button { start(.scan) } label: { Label("Scan the Code", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                    Button { start(.digits) } label: { Label("Connect Without the Camera", systemImage: "number.square").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                }
                .controlSize(.large)
                Text("Both devices must be on the same network, or joined by cable. The iPad will ask to use the local network: it is how it finds the Mac.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("The panels on the iPad and the Mac become one, with the keys of both. With a new Mac, a copy of this iPad’s panel is kept first, and you can restore it in Settings.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: 440)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }

    private func instruction(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(number, format: .number).font(.headline).foregroundStyle(.tint).frame(width: 22)
            Text(text).font(.title3)
        }
        .accessibilityElement(children: .combine)
    }

    /// Procurar na rede só depois deste toque, com a explicação já lida.
    private func start(_ method: Step) {
        attempt = method
        step = method
        model.link.start()
    }

    @ViewBuilder private func progress(_ pairing: PadPairing) -> some View {
        switch pairing {
        case .findingMac: waiting("Finding the Mac…", "Keep the code open on the Mac.")
        case .connecting(let name): waiting("Connecting to \(name)…", "This usually takes a moment.")
        case .waitingForApproval(let name): waiting("Now confirm on the Mac", "\(name) is asking whether this iPad may control it.")
        case .compare(let name, let code): compare(name, code)
        case .failed(let failure):
            ContentUnavailableView {
                Label("Not Connected", systemImage: "exclamationmark.triangle")
            } description: {
                Text(failure.message)
            } actions: {
                if failure == .localNetworkDenied { OpenSettingsButton().buttonStyle(.borderedProminent) }
                Button("Try Again") { cancel(to: attempt) }.buttonStyle(.bordered)
                Button("Choose Another Way") { cancel(to: .choose) }
            }
        }
    }

    private func waiting(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text(title).font(.title2.bold())
            Text(detail).foregroundStyle(.secondary)
            Button("Cancel") { cancel(to: .choose) }.buttonStyle(.bordered).padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .padding(28)
    }

    private func compare(_ name: String, _ code: String) -> some View {
        VStack(spacing: 20) {
            Text("Is this number on the Mac too?").font(.title2.bold())
            Text(verbatim: "\(code.prefix(3)) \(code.suffix(3))")
                .font(.system(size: 64, weight: .semibold, design: .monospaced))
                .minimumScaleFactor(0.5).lineLimit(1)
                .accessibilityLabel(code.map(String.init).joined(separator: " "))
            Text("If the numbers are different, another device may be pretending to be \(name).").foregroundStyle(.secondary)
            VStack(spacing: 12) {
                Button { client.confirmCode() } label: { Text("They Match").frame(maxWidth: 320) }.buttonStyle(.borderedProminent)
                Button(role: .cancel) { cancel(to: .choose) } label: { Text("They’re Different").frame(maxWidth: 320) }.buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .padding(28)
        .frame(maxWidth: 520)
    }

    private var finished: some View {
        let summary = LinkSummary(model.link, usesMac: true)
        return ContentUnavailableView {
            Label(summary.title, systemImage: summary.symbol)
        } description: {
            Text(summary.advice)
            if model.panel.store.hasCopyBeforeJoining {
                Text("The two panels are now one. To go back to the one this iPad had, open Settings.")
            }
        } actions: {
            Button("Done") { dismiss() }.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    /// O passo muda primeiro, para o fim do emparelhamento não parecer um sucesso.
    private func cancel(to next: Step) {
        step = .choose
        client.cancelPairing()
        step = next
    }
}

/// Macs à espera de comparar algarismos.
private struct DigitsStep: View {
    let client: PadClient
    let choose: (DiscoveredMac) -> Void

    var body: some View {
        let macs = client.discovered.filter(\.acceptsCode)
        if case .problem(.localNetworkDenied) = client.status {
            ContentUnavailableView {
                Label(LinkProblem.localNetworkDenied.title, systemImage: "wifi.exclamationmark")
            } description: {
                Text(LinkProblem.localNetworkDenied.advice)
            } actions: {
                OpenSettingsButton().buttonStyle(.borderedProminent)
            }
        } else if macs.isEmpty {
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text("Looking for a Mac…").font(.title2.bold())
                Text("On the Mac, choose to pair an iPad using a number instead of a QR code. The Mac then appears here on its own.").foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(28)
            .frame(maxWidth: 480)
        } else {
            List {
                Section("Choose Your Mac") {
                    ForEach(macs) { mac in
                        Button { choose(mac) } label: { Label(mac.name, systemImage: "macbook") }
                    }
                }
            }
        }
    }
}

/// A câmara, ou porque não se pode usar e o que fazer.
private struct ScanStep: View {
    private enum Access { case asking, granted, denied, missing }

    let found: (String) -> Void
    let useDigits: () -> Void
    @State private var access = Access.asking

    var body: some View {
        Group {
            switch access {
            case .asking: ProgressView()
            case .granted: camera
            case .denied:
                unavailable("Camera Not Allowed", "Allow the camera for \(AppModel.name) in Settings, or connect without it. Nothing is recorded.", canAllow: true)
            case .missing:
                unavailable("No Camera Available", "Connect without it instead, by comparing a number on both screens.", canAllow: false)
            }
        }
        .task {
            guard AVCaptureDevice.default(for: .video) != nil else { return access = .missing }
            access = await AVCaptureDevice.requestAccess(for: .video) ? .granted : .denied
        }
    }

    private var camera: some View {
        QRScanner(found: found, failed: { access = .missing })
            .accessibilityLabel("Camera")
            .overlay {
                RoundedRectangle(cornerRadius: 28).strokeBorder(.white, lineWidth: 4).frame(width: 240, height: 240)
                    .shadow(radius: 6).allowsHitTesting(false).accessibilityHidden(true)
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    Text("Point the camera at the code on the Mac").font(.headline)
                    Button("Connect Without the Camera", action: useDigits)
                }
                .padding(20)
                .floatingSurface(in: .rect(cornerRadius: 24))
                .padding()
            }
    }

    private func unavailable(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, canAllow: Bool) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "camera.fill")
        } description: {
            Text(detail)
        } actions: {
            Button("Connect Without the Camera", action: useDigits).buttonStyle(.borderedProminent)
            if canAllow { OpenSettingsButton() }
        }
    }
}
