import PainelStore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        @Bindable var preferences = model.preferences
        NavigationStack {
            Form {
                if model.demo == nil { connection } else { demonstration }
                Section {
                    Toggle("Key Sounds", isOn: $model.hasKeySounds)
                    Toggle("Follow the App in Front on the Mac", isOn: $preferences.followsFrontApp)
                } header: { Text("Panel") } footer: {
                    Text("Pages with chosen apps appear when one of those apps comes to the front. Choose them in the page options.")
                }
                Section {
                    Picker("Keep Screen On", selection: $preferences.keepAwake) {
                        Text("Never").tag(Preferences.KeepAwake.never)
                        Text("While Connected to the Mac").tag(Preferences.KeepAwake.whileConnected)
                        Text("Always").tag(Preferences.KeepAwake.always)
                    }
                    Picker("Dim After", selection: $preferences.dimAfter) {
                        ForEach(Preferences.dimChoices, id: \.self) { minutes in
                            if minutes == 0 { Text("Never") } else { Text(Duration.seconds(minutes * 60), format: .units(allowed: [.minutes], width: .wide)) }
                        }
                    }
                } header: { Text("Screen") } footer: {
                    Text("When the panel is dimmed, the first tap only wakes it, and the screen’s brightness goes back to what it was. It never dims while you use VoiceOver or Switch Control.")
                }
                if model.demo == nil {
                    TransferSection(store: model.panel.store)
                    if model.panel.store.hasCopyBeforeJoining { EarlierPanelSection(store: model.panel.store) }
                }
                Section("About") {
                    if model.demo == nil { Button("See a Demonstration", systemImage: "play.rectangle") { model.startDemo() } }
                    NavigationLink { PrivacyView() } label: { Label("Privacy", systemImage: "hand.raised") }
                    NavigationLink { CreditsView() } label: { Label("Licenses and Credits", systemImage: "doc.text") }
                    LabeledContent("Version", value: Self.version)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var connection: some View {
        let summary = LinkSummary(model.link, usesMac: model.preferences.usesMac)
        return Section("Mac") {
            NavigationLink { ConnectionView() } label: {
                LabeledContent { Text(summary.title) } label: { Label("Connection", systemImage: summary.symbol) }
            }
        }
    }

    private var demonstration: some View {
        Section {
            Button("Leave the Demonstration", systemImage: "xmark.circle") { model.leaveDemo(); dismiss() }
        } footer: {
            Text("The Mac is simulated and nothing you change here is kept. Your own panel is untouched.")
        }
    }

    private static let version: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? ""))"
    }()
}

/// Guardar o painel num ficheiro e voltar a abri-lo.
private struct TransferSection: View {
    let store: DeckStore
    @State private var export: PanelDocument?
    @State private var choosesFile = false
    @State private var incoming: Data?
    @State private var problem: String?
    @State private var missing = 0
    @State private var warnsMissing = false

    var body: some View {
        Section {
            Button("Export Panel…", systemImage: "square.and.arrow.up") {
                missing = store.missingImages().count
                if missing > 0 { warnsMissing = true } else { exportPanel() }
            }
            .confirmationDialog("Some images are missing", isPresented: $warnsMissing, titleVisibility: .visible) {
                Button("Export Anyway") { exportPanel() }
            } message: {
                Text("\(missing) images were chosen on the Mac and haven’t arrived here yet, so the file won’t have them. Connect the Mac and try again to include them.")
            }
            .fileExporter(isPresented: isShown($export), document: export, contentType: .json, defaultFilename: AppModel.name) { receive($0.map { _ in }) }
            Button("Import Panel…", systemImage: "square.and.arrow.down") { choosesFile = true }
                .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.json]) { result in receive(result.flatMap { url in Result { incoming = try Self.read(url) } }) }
                .confirmationDialog("Replace your panel?", isPresented: isShown($incoming), titleVisibility: .visible, presenting: incoming) { data in
                    Button("Replace Panel", role: .destructive) { receive(Result { try store.importData(data) }) }
                } message: { _ in Text("The pages, keys and themes in the file take the place of yours, also on the connected Mac. You can undo this while editing. Its keys can open websites, run your shortcuts and copy text, so import only files you trust.") }
        } header: { Text("Backup") } footer: {
            Text("The file includes your pages, keys, themes, notes and the images they use.")
        }
        .alert("That Didn’t Work", isPresented: isShown($problem), presenting: problem) { _ in } message: { Text($0) }
    }

    private func exportPanel() {
        do { export = PanelDocument(data: try store.exportData()) } catch { problem = error.localizedDescription }
    }

    private func isShown<Value: Sendable>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    private func receive(_ result: Result<Void, any Error>) {
        if case .failure(let error) = result { problem = error.localizedDescription }
    }

    private static func read(_ url: URL) throws -> Data {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }
}

/// O painel que este iPad tinha antes de se juntar ao de um Mac.
private struct EarlierPanelSection: View {
    let store: DeckStore
    @State private var asks = false

    var body: some View {
        Section {
            Button("Restore the Earlier Panel…", systemImage: "clock.arrow.circlepath") { asks = true }
                .confirmationDialog("Restore the panel from before joining the Mac?", isPresented: $asks, titleVisibility: .visible) {
                    Button("Restore Panel", role: .destructive) { store.restoreCopyBeforeJoining() }
                } message: { Text("It takes the place of the current panel, also on the connected Mac. You can undo this while editing.") }
        } footer: {
            Text("The panel this iPad had before it was joined with the Mac’s.")
        }
    }
}

private struct PanelDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
