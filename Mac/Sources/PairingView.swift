import AppKit
import CoreImage.CIFilterBuiltins
import PainelLink
import SwiftUI

/// Emparelhar um iPad: código QR ou comparação de seis algarismos, sempre com confirmação aqui.
struct PairingView: View {
    let model: AppModel
    @State private var method = PairingMethod.qr
    /// iPad que se permitiu; se a janela de emparelhamento fechar a seguir, correu bem.
    @State private var approved: String?
    @State private var isPaired = false
    @State private var attention: Int?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 20) {
            if isPaired {
                message("checkmark.circle.fill", .green, String(localized: "“\(approved ?? "iPad")” is paired"), String(localized: "It connects on its own when this app is open on the Mac and both devices are on the same network."))
                VStack(spacing: 6) {
                    LoginToggle()
                    Text("Keeps the iPad working after you restart the Mac.").font(.callout).foregroundStyle(.secondary)
                }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            } else if case .problem(.localNetworkDenied) = model.host.status {
                message("wifi.exclamationmark", .orange, LinkProblem.localNetworkDenied.title, LinkProblem.localNetworkDenied.advice)
                Button("Open System Settings") { openURL(SystemSettings.localNetwork) }.keyboardShortcut(.defaultAction)
            } else if let pairing = model.host.pairing {
                step(pairing)
            } else {
                message("pause.circle", .secondary, String(localized: "Pairing stopped"), String(localized: "Connections from iPads were turned off."))
                Button("Try Again", action: begin).keyboardShortcut(.defaultAction)
            }
        }
        .multilineTextAlignment(.center)
        .padding(28)
        .frame(width: 440)
        .frame(minHeight: 440)
        .onAppear(perform: begin)
        .onDisappear {
            model.host.reject()
            setAsking(false)
        }
        .onChange(of: needsAnswer) { setAsking($1) }
        .onChange(of: model.host.pairing == nil) { _, closed in if closed, approved != nil, model.acceptsPads { isPaired = true } }
    }

    private var needsAnswer: Bool {
        switch model.host.pairing?.step {
        case .askToAllow, .compare: true
        default: false
        }
    }

    /// Mostra o pedido na secretária onde a pessoa está, sem lhe tirar o teclado: um Enter a meio de um texto não pode permitir um iPad.
    /// Fica por cima até haver resposta: com outra app em uso, só pedir a frente deixava-o muitas vezes atrás dela.
    private func setAsking(_ asking: Bool) {
        attention.map(NSApp.cancelUserAttentionRequest)
        attention = nil
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix(WindowID.pairing.rawValue) == true }) else { return }
        window.level = asking ? .floating : .normal
        guard asking else { return }
        window.collectionBehavior.remove(.fullScreenNone)
        window.collectionBehavior.formUnion([.moveToActiveSpace, .fullScreenAuxiliary])
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.orderFrontRegardless()
        attention = NSApp.requestUserAttention(.criticalRequest)
    }

    private func begin() {
        approved = nil
        isPaired = false
        model.beginPairing(method)
    }

    @ViewBuilder private func step(_ pairing: HostPairing) -> some View {
        switch pairing.step {
        case .waiting:
            if let qr = pairing.qr { scan(qr) } else { waitForCode }
            HStack(spacing: 4) {
                Text("Valid for")
                Text(timerInterval: min(Date.now, pairing.expiresAt)...pairing.expiresAt).monospacedDigit()
            }
            .font(.callout).foregroundStyle(.secondary)
            linkProblem
            Button(method == .qr ? "Use a Number Instead" : "Use a QR Code Instead") {
                method = method == .qr ? .code : .qr
                begin()
            }
        case .askToAllow(let name):
            message("ipad.landscape", .accentColor, String(localized: "Allow “\(name)”?"), consent)
            choice(name, yes: "Allow", no: "Don’t Allow")
        case .compare(let name, let code):
            message("number", .accentColor, String(localized: "Is this number on “\(name)”?"), String(localized: "Allow it only if both screens show exactly the same number.") + "\n\n" + consent)
            Text(verbatim: "\(code.prefix(3)) \(code.suffix(3))")
                .font(.system(size: 52, weight: .semibold, design: .rounded)).monospacedDigit()
                .textSelection(.disabled)
                .accessibilityLabel(code.map(String.init).joined(separator: " "))
            choice(name, yes: "It’s the Same, Allow", no: "It’s Different")
        case .waitingForPad(let name):
            ProgressView().controlSize(.large)
            message(nil, .secondary, String(localized: "Confirm on “\(name)”"), String(localized: "Check the number on the iPad and confirm it there too."))
            Button("Cancel", role: .cancel) { refuse() }.keyboardShortcut(.cancelAction)
        case .failed(let failure):
            message("xmark.octagon.fill", .red, String(localized: "Not paired"), failure.message)
            linkProblem
            Button("Try Again", action: begin).keyboardShortcut(.defaultAction)
        }
    }

    private var consent: String {
        String(localized: "It will be able to edit this panel, open apps, run shortcuts and control sound on this Mac. It will also see which apps and shortcuts you have, the app in front and what is playing. You can remove it at any time in Settings.")
            + "\n\n" + String(localized: "The panels on the two devices are joined. This Mac keeps a copy of its own, which you can restore in Settings.")
    }

    /// A causa, quando é a própria ligação que não arranca.
    @ViewBuilder private var linkProblem: some View {
        if case .problem(let problem) = model.host.status {
            Label(problem.advice, systemImage: "exclamationmark.triangle.fill").font(.callout)
        }
    }

    @ViewBuilder private func scan(_ text: String) -> some View {
        message(nil, .secondary, String(localized: "Scan with your iPad"), String(localized: "Open \(AppInfo.name) on the iPad, choose to connect a Mac, and point the camera at this code."))
        if let image = QRCode.image(text) {
            Image(decorative: image, scale: 1)
                .interpolation(.none).resizable()
                .frame(width: 210, height: 210)
                .padding(16)
                .background(.white, in: .rect(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.separator) }
                .accessibilityElement()
                .accessibilityLabel("Pairing QR code")
        }
    }

    private var waitForCode: some View {
        VStack(spacing: 20) {
            message("ipad.landscape.and.iphone", .accentColor, String(localized: "Choose this Mac on your iPad"), String(localized: "Open \(AppInfo.name) on the iPad, choose to connect without the camera, and pick “\(model.macName)”."))
            ProgressView()
        }
    }

    /// Sem tecla Return: permitir pede um clique.
    private func choice(_ name: String, yes: LocalizedStringKey, no: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            Button(no, role: .cancel) { refuse() }.keyboardShortcut(.cancelAction)
            Button(yes) {
                approved = name
                model.approvePairing()
            }
        }
        .controlSize(.large)
    }

    private func refuse() {
        approved = nil
        model.host.reject()
        dismiss()
    }

    private func message(_ symbol: String?, _ color: Color, _ title: String, _ detail: String) -> some View {
        VStack(spacing: 10) {
            if let symbol { Image(systemName: symbol).font(.system(size: 44)).foregroundStyle(color).accessibilityHidden(true) }
            Text(title).font(.title2.bold())
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum QRCode {
    static func image(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}

enum SystemSettings {
    static let calendars = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars")!
    static let reminders = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Reminders")!
    static let localNetwork = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocalNetwork")!
    static let automation = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Automation")!
}
