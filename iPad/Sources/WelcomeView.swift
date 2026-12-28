import PainelThemes
import SwiftUI

/// Uma só folha, por cima do painel já utilizável: ligar um Mac, ou começar já sem ele.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2.fill").font(.system(size: 44)).foregroundStyle(.tint).accessibilityHidden(true)
                    Text("Welcome to \(AppModel.name)").font(.largeTitle.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                }
                VStack(alignment: .leading, spacing: 18) {
                    point("macbook.and.ipad", "Keys for your Mac", "Open apps, run shortcuts and control the sound with a tap.")
                    point("clock", "Useful on its own", "Clocks, timers, weather, notes and photos need no Mac.")
                    point("paintpalette", "Yours to arrange", "90 themes, and every key and page can be changed.")
                }
                .frame(maxWidth: 440)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .bottomBar {
            VStack(spacing: 10) {
                Button { model.finishWelcome(then: .pairing) } label: { Text("Connect a Mac").frame(maxWidth: 360) }.buttonStyle(.borderedProminent)
                Button { model.useWithoutMac() } label: { Text("Use Without a Mac").frame(maxWidth: 360) }.buttonStyle(.bordered)
                Button { model.startDemo() } label: { Text("See a Demonstration").frame(maxWidth: 360) }.buttonStyle(.bordered)
            }
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
    }

    private func point(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
