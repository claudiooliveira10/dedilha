import PainelModel
import PainelStore
import PainelThemes
import SwiftUI

/// Ajustes por cima do tema escolhido. Mantêm-se quando se muda de tema.
struct ThemeAdjustments: View {
    let store: DeckStore
    let target: ThemeTarget
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var selection: ThemeSelection { store.deck.appearance[target] }

    private func resolved(_ overrides: ThemeOverrides) -> ResolvedTheme {
        var selection = selection
        selection.overrides = overrides
        return resolveTheme(selection, custom: store.deck.customThemes, scheme: scheme, increasedContrast: contrast == .increased)
    }

    private var overrides: Binding<ThemeOverrides> {
        Binding(get: { selection.overrides }, set: { new in
            var appearance = store.deck.appearance
            appearance[target].overrides = new
            store.setAppearance(appearance)
        })
    }

    var body: some View {
        let current = selection.overrides, theme = resolved(current)
        PreviewAndForm(theme: theme, overrides: current) {
            Section { TintPicker(title: loc("Accent Color"), hex: overrides.accent) }
            Section {
                OptionStrip(title: loc("Key Shape"), options: KeyShape.allCases, selection: overrides.shape, preview: preview(\.shape), allowsNone: true)
                VStack(alignment: .leading) {
                    LabeledContent(loc("Space Between Keys"), value: current.spacing.formatted(.percent.precision(.fractionLength(0))))
                    Slider(value: overrides.spacing, in: 0.5...2, step: 0.1) { Text(loc("Space Between Keys")) }.labelsHidden()
                }
            }
            Section {
                picker(loc("Lettering"), overrides.type)
                picker(loc("When Pressed"), overrides.motion)
            }
            Section {
                Toggle(loc("Key Sounds"), isOn: overrides.soundEnabled)
                if current.soundEnabled {
                    picker(loc("Sound"), overrides.sound)
                    Button(loc("Play Sound"), systemImage: "speaker.wave.2") { KeyFeedback.shared.press(theme, current) }
                }
                if target == .mac || store.deck.appearance.linked {
                    Toggle(isOn: overrides.hapticsEnabled) {
                        Text(loc("Trackpad Feedback"))
                        Text(loc("On a Mac with a Force Touch trackpad."))
                    }
                }
            }
            Section {
                Button(loc("Remove All Adjustments"), systemImage: "arrow.counterclockwise") { overrides.wrappedValue = ThemeOverrides() }.disabled(current == ThemeOverrides())
            }
        }
        .navigationTitle(loc("Adjust"))
    }

    private func preview(_ part: WritableKeyPath<ThemeOverrides, KeyShape?>) -> (KeyShape?) -> ResolvedTheme {
        { option in
            var new = selection.overrides
            new[keyPath: part] = option
            return resolved(new)
        }
    }

    private func picker<Option: ThemeOption>(_ title: String, _ selection: Binding<Option?>) -> some View {
        Picker(title, selection: selection) {
            Text(loc("From the Theme")).tag(Option?.none)
            ForEach(Option.allCases, id: \.self) { Text($0.title).tag(Option?.some($0)) }
        }
    }
}

/// Amostra sempre visível ao lado (ou por cima) dos campos.
struct PreviewAndForm<Fields: View>: View {
    let theme: ResolvedTheme
    let overrides: ThemeOverrides
    @ViewBuilder let fields: Fields

    var body: some View {
        GeometryReader { space in
            let isWide = space.size.width > 760
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                VStack(spacing: 8) {
                    ThemePreview(theme: theme, tryingOut: overrides).clipShape(.rect(cornerRadius: 16))
                    Text(loc("Press the keys to try them.")).font(.footnote).foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: isWide ? space.size.width * 0.5 : min(440, space.size.height * 0.62))
                .frame(maxHeight: isWide ? .infinity : nil, alignment: .top)
                Form { fields }.formStyle(.grouped)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
