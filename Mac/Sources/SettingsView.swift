import PainelLink
import PainelModel
import PainelThemes
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        TabView {
            GeneralSettings(model: model).tabItem { Label("General", systemImage: "gearshape") }
            ThemeSettings(model: model).tabItem { Label("Theme", systemImage: "paintpalette") }
            PadSettings(model: model).tabItem { Label("iPad", systemImage: "ipad.landscape") }
            AIUsageSettings(model: model).tabItem { Label("AI Usage", systemImage: "gauge.with.needle") }
            Form { PermissionList(model: model) }.formStyle(.grouped).tabItem { Label("Permissions", systemImage: "hand.raised") }
            PrivacySettings().tabItem { Label("Privacy", systemImage: "lock.shield") }
            CreditsSettings().tabItem { Label("Credits", systemImage: "info.circle") }
        }
        .frame(width: 600, height: 460)
    }
}

private struct GeneralSettings: View {
    let model: AppModel

    var body: some View {
        Form {
            Section {
                LoginToggle()
            } footer: {
                Text("The app stays in the menu bar, ready for your iPad.")
            }
            Section {
                LabeledContent("Save a copy of your panel") { Button("Export…") { Task { await Dialog.exportPanel(model.store) } } }
                LabeledContent("Replace it with a saved one") { Button("Import…") { Task { await Dialog.importPanel(model.store) } } }
                if model.store.hasCopyBeforeJoining {
                    LabeledContent("Go back to the panel from before pairing") { Button("Restore…") { Task { await Dialog.restorePanel(model.store) } } }
                }
            } header: { Text("Panel") } footer: {
                Text("The file has your pages, keys, notes, themes and images. It isn’t encrypted.")
            }
            Section {
                Toggle("Show what plays in the browser", isOn: Binding(get: { model.showsBrowser }, set: model.setShowsBrowser))
            } header: { Text("Now Playing") } footer: {
                Text("Needs the Dedilha extension in Chrome, Edge or Brave. It talks only to this app, on this Mac.")
            }
        }
        .formStyle(.grouped)
    }
}

struct LoginToggle: View {
    @State private var login = SMAppService.mainApp.status
    @State private var problem: String?

    var body: some View {
        Group {
            Toggle("Open at login", isOn: Binding(get: { login == .enabled || login == .requiresApproval }, set: setLogin))
            if login == .requiresApproval {
                LabeledContent("macOS is waiting for your approval.") { Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() } }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill") }
        }
        // Pode mudar nas Definições do Sistema.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login = SMAppService.mainApp.status }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
        } catch { problem = error.localizedDescription }
        login = SMAppService.mainApp.status
    }
}

private struct ThemeSettings: View {
    let model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let selection = Binding(get: { model.themeSelection }, set: { model.themeSelection = $0 })
        Form {
            Section {
                LabeledContent("Theme") {
                    Text(verbatim: resolveTheme(selection.wrappedValue, custom: model.store.deck.customThemes, scheme: scheme, increasedContrast: false).theme.displayName)
                    Button("Choose…") { model.show(.themes) }
                }
                Toggle("Match light and dark appearance", isOn: selection.followsSystem)
                Toggle("Same theme on iPad and Mac", isOn: Binding(get: { model.store.deck.appearance.linked }, set: setLinked))
            }
            Section("When You Press a Key") {
                Toggle("Play a sound", isOn: selection.overrides.soundEnabled)
                Toggle("Trackpad feedback", isOn: selection.overrides.hapticsEnabled)
            }
        }
        .formStyle(.grouped)
    }

    /// Ligar leva o tema deste Mac para o iPad; separar deixa os dois como estão.
    private func setLinked(_ linked: Bool) {
        var appearance = model.store.deck.appearance
        let current = model.themeSelection
        appearance.linked = linked
        appearance.mac = current
        if linked { appearance.pad = current }
        model.store.setAppearance(appearance)
    }
}

private struct PadSettings: View {
    let model: AppModel
    @State private var forgetting: TrustedPeer?

    var body: some View {
        Form {
            Section {
                LinkSummary(model: model)
                Toggle("Let paired iPads connect", isOn: Binding(get: { model.acceptsPads }, set: model.setAcceptsPads))
            } footer: {
                Text("Only iPads you allowed can connect. The connection is encrypted and stays on your local network.")
            }
            Section("Paired iPads") {
                ForEach(model.host.trusted) { pad in
                    LabeledContent {
                        Button("Forget…") { forgetting = pad }
                    } label: {
                        Text(verbatim: pad.name)
                        Text("Last connected \(pad.lastSeen.formatted(date: .abbreviated, time: .shortened))")
                    }
                }
                if model.host.trusted.isEmpty {
                    Text("No iPad is paired yet.").foregroundStyle(.secondary)
                }
                Button("Pair iPad…") { model.show(.pairing) }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Forget “\(forgetting?.name ?? "")”?", isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }), presenting: forgetting) { pad in
            Button("Forget iPad", role: .destructive) { model.forget(pad.id) }
        } message: { _ in
            Text("It disconnects now and can’t control this Mac until you pair it again. Its copy of the panel stays on it.")
        }
    }
}

private struct PrivacySettings: View {
    var body: some View {
        Form {
            Section("What Stays With You") {
                Text("Your panel, notes, images and paired iPads are kept on your devices. There are no accounts, ads or usage tracking.")
                Text("The iPad and the Mac talk directly over your local network, with encryption. Nothing goes through our servers.")
                Text("While connected, an iPad you allowed receives your panel, the names and icons of the apps on this Mac, the names of your shortcuts, the app in front, what is playing, the volume and the processor, memory and network figures.")
                Text("If you turn them on, it also receives what plays in the browser and your AI usage percentages and reset times. Both are read on this Mac and aren’t saved.")
            }
            Section("Calendar and Reminders") {
                Text("The appointments and reminders widgets read the calendars and reminders on this device, only after you allow it. They are shown, never changed, saved or sent to the other device.")
            }
            Section("What Goes Out") {
                Text("If you use the weather widget, the city you search for and its approximate location are sent to Open-Meteo, which also sees your IP address. Without that widget, Open-Meteo receives nothing.")
                Text("Open-Meteo says its logs, which may include that location, are deleted after 90 days.")
                Link("Open-Meteo terms and privacy", destination: URL(string: "https://open-meteo.com/en/terms")!)
            }
        }
        .formStyle(.grouped)
    }
}

private struct CreditsSettings: View {
    var body: some View {
        Form {
            LabeledContent("Version", value: AppInfo.version)
            Section("Weather") {
                Text("Weather data by Open-Meteo, under CC BY 4.0. Values are rounded. City names by GeoNames, under CC BY 4.0.")
                Link("Open-Meteo", destination: URL(string: "https://open-meteo.com")!)
                Link("GeoNames", destination: URL(string: "https://www.geonames.org")!)
                Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
            }
            Section("Licenses") {
                Text("The app contains no third-party code. Symbols are Apple’s SF Symbols.")
            }
        }
        .formStyle(.grouped)
    }
}
