import PainelLink
import SwiftUI

/// Estado da ligação com a causa e a solução, e os Macs de confiança. Precisa de uma navegação à volta.
struct ConnectionView: View {
    @Environment(AppModel.self) private var model
    @State private var doomed: TrustedPeer?

    var body: some View {
        let summary = LinkSummary(model.link, usesMac: model.preferences.usesMac), trusted = model.link.client.trusted
        Form {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    Group {
                        if summary.isBusy { ProgressView() } else {
                            Image(systemName: summary.symbol).font(.title).foregroundStyle(summary.isProblem ? AnyShapeStyle(.orange) : AnyShapeStyle(.tint))
                        }
                    }
                    .frame(width: 44, height: 36).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(summary.title).font(.headline)
                        Text(summary.advice).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
                switch summary.fix {
                case .openSettings: OpenSettingsButton()
                case .retry: Button("Try Again", systemImage: "arrow.clockwise") { model.link.retry() }
                case nil where summary.isBusy:
                    // Fica no lugar durante as tentativas automáticas, para a lista não saltar debaixo do dedo.
                    Button("Try Again", systemImage: "arrow.clockwise") {}.disabled(true)
                case .pair, nil: EmptyView()
                }
            }
            if !trusted.isEmpty {
                Section {
                    ForEach(trusted) { mac in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(verbatim: mac.name)
                                Text("Last connected \(mac.lastSeen.formatted(date: .abbreviated, time: .shortened))").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Forget", role: .destructive) { doomed = mac }.buttonStyle(.borderless)
                                .accessibilityLabel("Forget \(mac.name)")
                        }
                    }
                } header: { Text("Paired Macs") } footer: { Text("Only paired Macs can connect to this iPad.") }
            }
            Section {
                NavigationLink { PairingView() } label: { Label(trusted.isEmpty ? "Connect a Mac" : "Connect Another Mac", systemImage: "plus") }
            }
        }
        .navigationTitle("Connection")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Forget \(doomed?.name ?? "")?", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                            titleVisibility: .visible, presenting: doomed) { mac in
            Button("Forget This Mac", role: .destructive) { model.link.forget(mac) }
        } message: { _ in Text("To use it again, you’ll need to connect it from the start. Your panel stays on this iPad.") }
    }
}
