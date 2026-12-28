import PainelLink
import SwiftUI

/// O estado da ligação em palavras: o que se passa, porquê e o que fazer.
struct LinkSummary {
    enum Fix { case pair, openSettings, retry }

    let symbol: String
    let title: String
    let advice: String
    var isProblem = false
    var isBusy = false
    var fix: Fix?

    @MainActor init(_ link: MacLink, usesMac: Bool) {
        let client = link.client
        guard usesMac, !client.trusted.isEmpty || client.status.isProblem else {
            self.init(symbol: "macbook.slash", title: String(localized: "No Mac"),
                      advice: String(localized: "Clocks, timers, weather, notes and photos work without one. Connect a Mac to use the other keys."), fix: .pair)
            return
        }
        switch client.status {
        case .idle, .searching:
            self.init(symbol: "magnifyingglass", title: String(localized: "Looking for your Mac"),
                      advice: String(localized: "Keep \(AppModel.name) open on the Mac, on the same network as this iPad or joined by cable."), isBusy: true)
        case .connecting(let name):
            self.init(symbol: "magnifyingglass", title: String(localized: "Connecting to \(name)"), advice: String(localized: "This usually takes a moment."), isBusy: true)
        case .connected(let mac):
            self.init(symbol: "macbook.and.ipad", title: mac.name, advice: String(localized: "Connected. Keys act on this Mac."))
        case .problem(let problem):
            let fix: Fix = switch problem {
            case .notTrusted: .pair
            case .localNetworkDenied: .openSettings
            case .macNotFound, .versionMismatch, .network: .retry
            }
            self.init(symbol: "exclamationmark.triangle.fill", title: problem.title, advice: problem.advice, isProblem: true, fix: fix)
        }
    }

    private init(symbol: String, title: String, advice: String, isProblem: Bool = false, isBusy: Bool = false, fix: Fix? = nil) {
        self.symbol = symbol; self.title = title; self.advice = advice; self.isProblem = isProblem; self.isBusy = isBusy; self.fix = fix
    }
}

private extension LinkStatus {
    var isProblem: Bool { if case .problem = self { true } else { false } }
}

/// Definições desta app, onde se dão as autorizações recusadas.
struct OpenSettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Open Settings", systemImage: "gear") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }
}
