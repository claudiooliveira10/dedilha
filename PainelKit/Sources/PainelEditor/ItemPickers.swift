import PainelModel
import PainelWidgets
import SwiftUI

/// Escolha de uma app do Mac.
struct AppPicker: View {
    let catalog: MacCatalog
    let choose: (MacApp) -> Void
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetFrame(title: loc("Choose an App"), search: $search) {
            AppList(catalog: catalog, search: search) { app in
                Button {
                    choose(app)
                    dismiss()
                } label: { AppLabel(app: app, catalog: catalog) }
            }
            .searchable(text: $search, prompt: loc("Search apps"))
        }
    }
}

/// Escolha de várias apps.
struct AppSetPicker: View {
    let catalog: MacCatalog
    @Binding var selection: [String]
    @State private var search = ""

    var body: some View {
        SheetFrame(title: loc("Show for Apps"), search: $search) {
            AppList(catalog: catalog, search: search) { app in
                Toggle(isOn: Binding(get: { selection.contains(app.bundleID) }, set: { on in
                    if on { selection.append(app.bundleID) } else { selection.removeAll { $0 == app.bundleID } }
                })) { AppLabel(app: app, catalog: catalog) }
            }
            .searchable(text: $search, prompt: loc("Search apps"))
        }
    }
}

private struct AppLabel: View {
    let app: MacApp
    let catalog: MacCatalog
    var body: some View {
        HStack(spacing: 10) {
            IconThumb(icon: .app(bundleID: app.bundleID), catalog: catalog)
            Text(app.name).foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}

private struct AppList<Row: View>: View {
    let catalog: MacCatalog
    let search: String
    @ViewBuilder let row: (MacApp) -> Row

    private var found: [MacApp] { search.isEmpty ? catalog.apps : catalog.apps.filter { $0.name.localizedStandardContains(search) } }

    var body: some View {
        List(found) { row($0) }
            .buttonStyle(.plain)
            .overlay {
                if catalog.apps.isEmpty { MissingFromMac(catalog: catalog, what: .apps) } else if found.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .task { if catalog.apps.isEmpty { catalog.refresh() } }
    }
}

/// Explica porque não há apps ou atalhos para escolher, e o que fazer.
struct MissingFromMac: View {
    enum What { case apps, shortcuts }
    let catalog: MacCatalog
    let what: What
    @Environment(WidgetData.self) private var data: WidgetData?

    private var isConnected: Bool { data?.isConnected ?? true }

    var body: some View {
        ContentUnavailableView {
            Label(what == .apps ? loc("No Apps Yet") : loc("No Shortcuts Yet"), systemImage: what == .apps ? "square.grid.2x2" : "square.stack.3d.up")
        } description: {
            Text(description)
        } actions: {
            if what == .shortcuts, let request = catalog.requestShortcutsAccess {
                Button(loc("Allow Access to Shortcuts…"), action: request)
            }
            // Sem ligação, pedir outra vez não faz nada; a lista chega sozinha quando o Mac se ligar.
            if isConnected { Button(loc("Try Again"), action: catalog.refresh) }
        }
    }

    private var description: String {
        switch what {
        case .apps:
            ThemeTarget.current == .mac ? loc("The list of apps could not be read.")
                : isConnected ? loc("The list has not arrived from the Mac yet.") : loc("The apps come from your Mac. They appear here when it is connected.")
        case .shortcuts:
            ThemeTarget.current == .mac ? loc("Create one in the Shortcuts app, or allow access so the list can be shown.")
                : loc("The shortcuts come from your Mac. Connect it, and allow access to Shortcuts there. You can also type the name.")
        }
    }
}

/// Escolha de um atalho pelo nome.
struct ShortcutPicker: View {
    let catalog: MacCatalog
    let choose: (String) -> Void
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var found: [String] { search.isEmpty ? catalog.shortcuts : catalog.shortcuts.filter { $0.localizedStandardContains(search) } }

    var body: some View {
        SheetFrame(title: loc("Choose a Shortcut"), search: $search) {
            List(found, id: \.self) { name in
                Button {
                    choose(name)
                    dismiss()
                } label: {
                    Label(name, systemImage: "square.stack.3d.up").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
            }
            .buttonStyle(.plain)
            .searchable(text: $search, prompt: loc("Search shortcuts"))
            .overlay {
                if catalog.shortcuts.isEmpty { MissingFromMac(catalog: catalog, what: .shortcuts) } else if found.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .task { if catalog.shortcuts.isEmpty { catalog.refresh() } }
        }
    }
}
