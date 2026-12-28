import PainelLink
import SwiftUI

/// Janela da barra de menus: ligação, painel rápido e o essencial.
struct MenuPopover: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                LinkSummary(model: model)
                Spacer(minLength: 0)
                if !model.isPadConnected { Button("Pair iPad…") { model.show(.pairing) } }
            }
            .padding(14)
            if let issue = model.store.storageIssue {
                Label(issue.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.horizontal, .bottom], 14)
            }
            ThemedPanel(model: model, session: model.quick, opensEditor: true)
                .frame(height: 440)
            HStack(spacing: 4) {
                Button("Open Panel", systemImage: "macwindow") { model.show(.main) }.labelStyle(.titleAndIcon)
                Spacer()
                Button("Edit Panel", systemImage: "slider.horizontal.3") { model.edit(page: model.quick.page) }.help("Edit Panel")
                Button("Themes", systemImage: "paintpalette") { model.show(.themes) }.help("Themes")
                Button("Settings", systemImage: "gearshape") {
                    NSApp.activate()
                    openSettings()
                }
                .help("Settings")
                Button("Quit", systemImage: "power") { NSApp.terminate(nil) }.help("Quit \(AppInfo.name)")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.accessoryBar)
            .padding(10)
        }
        .frame(width: 580)
    }
}

/// Estado da ligação ao iPad, com o que fazer se houver um problema.
struct LinkSummary: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(model.isPadConnected ? Color.accentColor : .secondary)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch model.host.status {
        case .problem: "exclamationmark.triangle.fill"
        case .connected, .idle, .searching, .connecting: "ipad.landscape"
        }
    }

    private var title: String {
        switch model.host.status {
        case .idle: String(localized: "iPad connection is off")
        case .searching where model.host.trusted.isEmpty: String(localized: "No iPad paired")
        case .searching, .connecting: String(localized: "Waiting for your iPad")
        case .connected(let pad): pad.name
        case .problem(let problem): problem.title
        }
    }

    private var detail: String {
        switch model.host.status {
        case .idle: String(localized: "The panel works on this Mac.")
        case .searching where model.host.trusted.isEmpty: String(localized: "Pair one to control this Mac from it.")
        case .searching, .connecting: String(localized: "Open \(AppInfo.name) on the iPad, on the same network.")
        case .connected: String(localized: "Connected and in sync")
        case .problem(let problem): problem.advice
        }
    }
}
