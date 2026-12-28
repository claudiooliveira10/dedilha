import PainelModel
import PainelStore
import SwiftUI

/// Campos de uma ação, para pôr dentro de um `Form`: o tipo e os parâmetros desse tipo.
struct ActionFields: View {
    @Binding var action: DeckAction
    let store: DeckStore
    let catalog: MacCatalog
    /// Página onde a tecla está: não se oferece para abrir.
    var page: UUID?
    var isStep = false

    private enum Sheet: Identifiable {
        case app, shortcut, steps
        var id: Self { self }
    }

    @State private var sheet: Sheet?

    private var pages: [Page] { store.deck.pages }
    private var otherPages: [Page] { store.orderedPages().map(\.page).filter { $0.id != page } }

    private var kinds: [[ActionKind]] {
        guard isStep else { return ActionKind.groups.map { $0.filter { $0 != .page || !otherPages.isEmpty } } }
        // Um passo antigo ou importado pode ter um tipo que já não se oferece: continua visível.
        let current = ActionKind(action)
        return ActionKind.stepGroups.joined().contains(current) ? ActionKind.stepGroups : [[current]] + ActionKind.stepGroups
    }

    var body: some View {
        Group {
            Picker(loc("Type"), selection: Binding(get: { ActionKind(action) }, set: { if $0 != ActionKind(action) { action = $0.newAction(page: otherPages.first?.id) } })) {
                ForEach(kinds, id: \.self) { group in
                    Section { ForEach(group) { Label($0.title, systemImage: $0.symbol).tag($0) } }
                }
            }
            parameters
            if let problem = action.problem(pages: pages) { Notice(text: problem) }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .app: AppPicker(catalog: catalog) { action = .openApp(bundleID: $0.bundleID, name: $0.name) }
            case .shortcut: ShortcutPicker(catalog: catalog) { action = .runShortcut(name: $0, input: shortcutInput) }
            case .steps: SequenceEditor(steps: steps, store: store, catalog: catalog)
            }
        }
    }

    @ViewBuilder private var parameters: some View {
        switch action {
        case .openApp(let bundleID, let name):
            ChoiceRow(title: loc("App"), spokenValue: bundleID.isEmpty ? loc("Choose…") : name, action: { sheet = .app }) {
                if bundleID.isEmpty { Text(loc("Choose…")) } else {
                    IconThumb(icon: .app(bundleID: bundleID), catalog: catalog, side: 20)
                    Text(name)
                }
            }
        case .openURL(let text):
            LinkField(link: Binding(get: { text }, set: { action = .openURL($0) }))
        case .openOnPad(let address, let name):
            Picker(loc("App"), selection: Binding(get: { PadApp.named(address)?.address ?? "" }, set: { action = PadApp.named($0)?.action ?? .openOnPad(address: "", name: "") })) {
                Text(loc("Another App")).tag("")
                ForEach(PadApp.all) { Text($0.name).tag($0.address) }
            }
            if PadApp.named(address) == nil {
                NameField(title: loc("App name"), text: Binding(get: { name }, set: { action = .openOnPad(address: address, name: $0) }))
                LinkField(link: Binding(get: { address }, set: { action = .openOnPad(address: $0, name: name) }), warns: false)
            }
            Text(loc("Opens the app on this iPad, without the Mac. The iPad only opens apps that have an address, such as youtube://.")).font(.footnote).foregroundStyle(.secondary)
        case .runShortcut(let name, let input):
            NameField(title: loc("Shortcut name"), text: Binding(get: { name }, set: { action = .runShortcut(name: $0, input: input) }))
            Button(loc("Choose from the List…")) { sheet = .shortcut }
            TextField(loc("Text to send"), text: Binding(get: { input ?? "" }, set: { action = .runShortcut(name: name, input: $0.isEmpty ? nil : $0) }), prompt: Text(loc("Optional")), axis: .vertical)
                .lineLimit(1...4)
        case .copyText(let text):
            TextField(loc("Text"), text: Binding(get: { text }, set: { action = .copyText($0) }), axis: .vertical).lineLimit(3...8)
        case .media(let command):
            Picker(loc("Control"), selection: Binding(get: { command }, set: { action = .media($0) })) {
                ForEach(MediaCommand.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            Text(loc("Works with Music and Spotify.")).font(.footnote).foregroundStyle(.secondary)
        case .volume(let command):
            VolumeFields(command: Binding(get: { command }, set: { action = .volume($0) }))
        case .openPage(let id):
            Picker(loc("Page"), selection: Binding(get: { id }, set: { action = .openPage($0) })) {
                if !otherPages.contains(where: { $0.id == id }) { Text(pages.first { $0.id == id }?.name ?? loc("Missing page")).tag(id) }
                ForEach(otherPages) { Text($0.name).tag($0.id) }
            }
        case .sequence(let steps):
            ForEach(steps.prefix(4)) { StepLabel(step: $0, store: store) }
            Button(steps.isEmpty ? loc("Add Steps…") : loc("Edit \(steps.count) Steps…")) { sheet = .steps }
        case .openScreenshotTool:
            Text(loc("Opens the Mac’s screenshot tool, where you choose what to capture.")).font(.footnote).foregroundStyle(.secondary)
        case .toggleKeepAwake:
            Text(loc("Press once to keep the Mac awake and again to let it sleep.")).font(.footnote).foregroundStyle(.secondary)
        case .none, .toggleMicMute, .startScreenSaver, .goBack:
            EmptyView()
        }
    }

    private var shortcutInput: String? { if case .runShortcut(_, let input) = action { input } else { nil } }

    private var steps: Binding<[ActionStep]> {
        Binding(get: { if case .sequence(let steps) = action { steps } else { [] } }, set: { action = .sequence($0) })
    }
}


/// Endereço web: guarda-se já com "https://", mas o texto escrito não salta debaixo dos dedos.
private struct LinkField: View {
    @Binding var link: String
    var warns = true
    @State private var typed = ""

    var body: some View {
        TextField(loc("Address"), text: $typed, prompt: Text(verbatim: "https://"))
            .autocorrectionDisabled()
            #if os(iOS)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            #endif
            .onAppear { typed = link }
            .onChange(of: typed) { let new = LinkCheck.normalised(typed); if new != link { link = new } }
            .onChange(of: link) { if LinkCheck.normalised(typed) != link { typed = link } }
            .onSubmit { typed = link }
        if warns, LinkCheck(link) == .needsConfirmation {
            Text(loc("This link opens another app. The Mac asks before opening it.")).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct VolumeFields: View {
    @Binding var command: VolumeCommand

    private enum Choice: Hashable, CaseIterable { case up, down, mute, level }

    private var choice: Choice {
        switch command {
        case .up: .up
        case .down: .down
        case .toggleMute: .mute
        case .set: .level
        }
    }

    var body: some View {
        Picker(loc("Control"), selection: Binding(get: { choice }, set: { new in
            command = switch new {
            case .up: .up
            case .down: .down
            case .mute: .toggleMute
            case .level: .set(0.5)
            }
        })) {
            Text(VolumeCommand.up.title).tag(Choice.up)
            Text(VolumeCommand.down.title).tag(Choice.down)
            Text(VolumeCommand.toggleMute.title).tag(Choice.mute)
            Text(loc("Exact Level")).tag(Choice.level)
        }
        if case .set(let level) = command {
            LabeledContent(loc("Level")) {
                HStack {
                    Slider(value: Binding(get: { level }, set: { command = .set(($0 * 20).rounded() / 20) }), in: 0...1) { Text(loc("Level")) }.labelsHidden()
                    Text(level, format: .percent.precision(.fractionLength(0))).monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                }
            }
        }
    }
}

struct StepLabel: View {
    let step: ActionStep
    let store: DeckStore

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(step.action.suggestedTitle(pages: store.deck.pages)).lineLimit(1)
                if let problem = step.action.problem(pages: store.deck.pages) {
                    Text(problem).font(.caption).foregroundStyle(.secondary)
                } else if step.delayAfter > 0 {
                    Text(loc("then wait \(Self.seconds(step.delayAfter))")).font(.caption).foregroundStyle(.secondary)
                }
            }
        } icon: { Image(systemName: ActionKind(step.action).symbol) }
    }

    static func seconds(_ value: Double) -> String { Duration.seconds(value).formatted(.units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: value == value.rounded() ? 0 : 1))) }
}

/// Passos de uma sequência: juntar, ordenar, apagar e abrir cada um para o alterar.
struct SequenceEditor: View {
    @Binding var steps: [ActionStep]
    let store: DeckStore
    let catalog: MacCatalog
    @State private var path: [UUID] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(steps) { step in
                        NavigationLink(value: step.id) { StepLabel(step: step, store: store) }
                            .contextMenu { commands(step) }
                            .accessibilityActions { commands(step) }
                    }
                    .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { steps.remove(atOffsets: $0) }
                } footer: {
                    if !steps.isEmpty { Text(loc("Steps run in order. If one fails, the rest do not run.")).font(.footnote) }
                }
            }
            .overlay {
                if steps.isEmpty {
                    ContentUnavailableView(loc("No Steps"), systemImage: "list.number", description: Text(loc("Add what the Mac should do, in order.")))
                }
            }
            .navigationTitle(loc("Sequence"))
            .navigationDestination(for: UUID.self) { StepEditor(id: $0, steps: $steps, store: store, catalog: catalog) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu(loc("Add Step"), systemImage: "plus") {
                        ForEach(ActionKind.stepGroups, id: \.self) { group in
                            Section { ForEach(group) { kind in Button(kind.title, systemImage: kind.symbol) { add(kind) } } }
                        }
                    }
                    .disabled(steps.count >= DeckAction.maxSteps)
                }
                ToolbarItem(placement: .confirmationAction) { Button(loc("Done")) { dismiss() } }
            }
        }
        .closesWithEscape()
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 500, minHeight: 420, idealHeight: 520)
        #endif
    }

    @ViewBuilder private func commands(_ step: ActionStep) -> some View {
        if let index = steps.firstIndex(where: { $0.id == step.id }) {
            if index > 0 { Button(loc("Move Up"), systemImage: "arrow.up") { steps.swapAt(index, index - 1) } }
            if index < steps.count - 1 { Button(loc("Move Down"), systemImage: "arrow.down") { steps.swapAt(index, index + 1) } }
            Button(loc("Delete"), systemImage: "trash", role: .destructive) { steps.remove(at: index) }
        }
    }

    private func add(_ kind: ActionKind) {
        let step = ActionStep(action: kind.newAction(page: nil))
        steps.append(step)
        if step.action.problem(pages: []) != nil { path = [step.id] }
    }
}

private struct StepEditor: View {
    let id: UUID
    @Binding var steps: [ActionStep]
    let store: DeckStore
    let catalog: MacCatalog

    var body: some View {
        if let index = steps.firstIndex(where: { $0.id == id }) {
            // Procura outra vez ao escrever: entretanto a ordem pode ter mudado no outro aparelho.
            let step = Binding(get: { steps.first { $0.id == id } ?? steps[index] }, set: { new in if let i = steps.firstIndex(where: { $0.id == id }) { steps[i] = new } })
            Form {
                Section { ActionFields(action: step.action, store: store, catalog: catalog, isStep: true) }
                Section {
                    Stepper(value: step.delayAfter, in: 0...60, step: 0.5) {
                        LabeledContent(loc("Wait afterwards"), value: StepLabel.seconds(step.wrappedValue.delayAfter))
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(step.wrappedValue.action.suggestedTitle(pages: store.deck.pages))
        } else {
            ContentUnavailableView(loc("This step was deleted."), systemImage: "trash")
        }
    }
}
