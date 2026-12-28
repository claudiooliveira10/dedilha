import PainelModel
import PainelStore
import PainelThemes
import PainelWidgets
import SwiftUI

/// Editor de um tema próprio: cores com verificação de contraste, superfícies, letra e resposta ao toque.
struct ThemeEditor: View {
    let store: DeckStore
    let id: UUID
    let target: ThemeTarget
    /// Cópia de trabalho: a amostra muda logo, e o painel é gravado quando se para de mexer.
    @State private var draft: Theme
    @State private var lastSaved: Theme?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(store: DeckStore, id: UUID, target: ThemeTarget) {
        self.store = store; self.id = id; self.target = target
        _draft = State(initialValue: store.deck.customThemes.first { $0.id == id }?.theme ?? ThemeCatalog.shared.themes[0])
    }

    private var stored: CustomTheme? { store.deck.customThemes.first { $0.id == id } }

    var body: some View {
        if let stored {
            editor
                .navigationTitle(draft.name.isEmpty ? loc("Theme") : draft.name)
                .toolbar {
                    ToolbarItem { ShareLink(item: ThemeFile(theme: draft), preview: SharePreview(draft.name)) }
                    ToolbarItem(placement: .primaryAction) { use }
                }
                .task(id: draft) {
                    try? await Task.sleep(for: .milliseconds(300))
                    if !Task.isCancelled { save() }
                }
                .onDisappear(perform: save)
                // Anular, refazer ou uma alteração vinda do outro aparelho.
                .onChange(of: stored.theme) {
                    guard stored.theme != lastSaved else { return }
                    draft = stored.theme
                    lastSaved = stored.theme
                }
        } else {
            ContentUnavailableView(loc("This theme was deleted."), systemImage: "paintpalette")
        }
    }

    private var isInUse: Bool { store.deck.appearance[target].themeID == id.uuidString }

    private var use: some View {
        Button(isInUse ? loc("In Use") : loc("Use Theme")) {
            save()
            var appearance = store.deck.appearance
            appearance[target].choose(draft, id: id.uuidString, in: scheme)
            store.setAppearance(appearance)
        }
        .disabled(isInUse)
    }

    private func save() {
        guard var custom = stored, custom.theme != draft else { return }
        custom.theme = draft
        lastSaved = draft
        store.upsert(custom)
    }

    private var editor: some View {
        PreviewAndForm(theme: draft.resolved(increasedContrast: contrast == .increased), overrides: sounding) {
            Section { NameField(title: loc("Name"), text: $draft.name) }
            contrastSection
            Section(loc("Background")) {
                ForEach(PaletteRole.backgroundRoles, content: color)
                strip(loc("Pattern"), \.pattern, isBackground: true)
            }
            Section(loc("Key Colors")) { ForEach(PaletteRole.keyRoles, content: color) }
            Section(loc("Key Surface")) {
                strip(loc("Shape"), \.shape)
                strip(loc("Material"), \.material)
                strip(loc("Outline"), \.border)
                strip(loc("Depth"), \.depth)
            }
            Section {
                picker(loc("Lettering"), \.type)
                Picker(loc("Widget Display"), selection: $draft.widgetFace) { ForEach(WidgetFace.allCases, id: \.self) { Text($0.title).tag($0) } }
            }
            Section(loc("Response")) {
                picker(loc("When Pressed"), \.motion)
                picker(loc("Sound"), \.sound)
                Button(loc("Play Sound"), systemImage: "speaker.wave.2") { KeyFeedback.shared.press(draft.resolved(increasedContrast: false), sounding) }
                    .disabled(draft.sound == .mudo)
                picker(loc("Trackpad Feedback"), \.haptic)
            }
            counterpart
        }
        .onChange(of: draft.palette.background) {
            let character: ThemeCharacter = draft.resolved(increasedContrast: false).backgroundScheme == .dark ? .escuro : .claro
            guard character != draft.character else { return }
            draft.character = character
            // O parceiro tem de ser do carácter oposto.
            if draft.partnerID.flatMap(ThemeCatalog.shared.theme)?.character == character { draft.partnerID = nil }
        }
    }

    /// Ao experimentar, o som ouve-se mesmo que o painel o tenha desligado.
    private var sounding: ThemeOverrides {
        var overrides = ThemeOverrides()
        overrides.soundEnabled = true
        return overrides
    }

    @ViewBuilder private var contrastSection: some View {
        let issues = draft.palette.issues
        Section {
            if issues.isEmpty {
                Notice(text: loc("All text and outlines are easy to see."), symbol: "checkmark.circle.fill", color: .green)
            } else {
                ForEach(issues) { issue in
                    HStack(spacing: 12) {
                        Notice(text: "\(issue.role.title): \(issue.message)")
                        Spacer(minLength: 0)
                        HStack(spacing: 4) {
                            swatch(issue.chosen)
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                            swatch(issue.corrected)
                        }
                        .accessibilityHidden(true)
                    }
                }
                Button(loc("Use the Readable Colors"), systemImage: "wand.and.sparkles") { draft.palette = draft.palette.corrected() }
            }
        } header: { Text(loc("Contrast")) } footer: {
            if !issues.isEmpty { Text(loc("Until you change them, the panel shows the readable color on the right.")) }
        }
    }

    private func swatch(_ hex: String) -> some View {
        RoundedRectangle(cornerRadius: 6).fill(Color(hex: hex) ?? .clear).stroke(.separator, lineWidth: 1).frame(width: 26, height: 26)
    }

    private var counterpart: some View {
        Section {
            Picker(draft.character == .claro ? loc("In Dark Mode") : loc("In Light Mode"), selection: $draft.partnerID) {
                Text(loc("Stay the Same")).tag(String?.none)
                ForEach(ThemeCatalog.shared.themes.filter { $0.character != draft.character }.sorted { $0.displayName < $1.displayName }) { Text($0.displayName).tag(String?.some($0.id)) }
            }
        } footer: { Text(loc("Used when the panel follows light and dark.")) }
    }

    private func color(_ role: PaletteRole) -> some View {
        ColorPicker(role.title, selection: $draft.palette[dynamicMember: role.keyPath].color, supportsOpacity: false)
    }

    private func strip<Option: ThemeOption>(_ title: String, _ part: WritableKeyPath<Theme, Option>, isBackground: Bool = false) -> some View {
        OptionStrip(title: title, options: Option.allCases, selection: Binding(get: { draft[keyPath: part] }, set: { if let new = $0 { draft[keyPath: part] = new } }), preview: { option in
            var theme = draft
            if let option { theme[keyPath: part] = option }
            return theme.resolved(increasedContrast: contrast == .increased)
        }, isBackground: isBackground)
    }

    private func picker<Option: ThemeOption>(_ title: String, _ part: WritableKeyPath<Theme, Option>) -> some View {
        Picker(title, selection: $draft[dynamicMember: part]) { ForEach(Option.allCases, id: \.self) { Text($0.title).tag($0) } }
    }
}
