import AppKit
import EventKit
import PainelMacActions
import PainelModel
import SwiftUI

/// Permissões, para que servem e quando são pedidas. Nada é pedido só por abrir isto.
struct PermissionList: View {
    let model: AppModel
    @State private var status: [PermissionKind: PermissionStatus] = [:]
    @State private var calendars = EKEventStore.authorizationStatus(for: .event)
    @State private var reminders = EKEventStore.authorizationStatus(for: .reminder)
    @Environment(\.openURL) private var openURL

    private var kinds: [PermissionKind] {
        let hasSpotify = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil
        return [.automationShortcuts, .automationMusic] + (hasSpotify ? [.automationSpotify] : [])
    }

    var body: some View {
        Group {
            row("network", Text("Local network"), Text("To talk to your iPad. macOS asks the first time you pair one.")) {
                if case .problem(.localNetworkDenied) = model.host.status {
                    Button("Open Settings") { openURL(SystemSettings.localNetwork) }
                }
            }
            ForEach(kinds, id: \.self) { kind in
                row(kind.symbol, Text(kind.appName), Text(detail(kind))) { control(kind) }
            }
            agendaRow("calendar", "Calendar", calendars, SystemSettings.calendars)
            agendaRow("checklist", "Reminders", reminders, SystemSettings.reminders)
            if !model.mac.allowedSchemes.isEmpty {
                row("link", Text("Links that open without asking"), Text(verbatim: model.mac.allowedSchemes.sorted().formatted())) {
                    Button("Ask Again") { model.mac.allowedSchemes = [] }
                }
            }
        }
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await refresh() } }
    }

    private func row(_ symbol: String, _ title: Text, _ detail: Text, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).frame(width: 28).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                title
                detail.font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control()
        }
    }

    private func agendaRow(_ symbol: String, _ title: LocalizedStringKey, _ access: EKAuthorizationStatus, _ settings: URL) -> some View {
        let isRefused = access != .fullAccess && access != .notDetermined
        return row(symbol, Text(title), isRefused ? Text("Access was refused. Turn it on in System Settings.") : Text("To show what is coming up. macOS asks the first time you use the widget.")) {
            if isRefused { Button("Open Settings") { openURL(settings) } } else if access == .fullAccess { allowed }
        }
    }

    private var allowed: some View { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary) }

    private func detail(_ kind: PermissionKind) -> LocalizedStringKey {
        switch (kind, status[kind]) {
        case (_, .denied): "Access was refused. Turn it on in System Settings, under Automation."
        case (.automationShortcuts, _): "To list and run your shortcuts. macOS asks the first time you use one."
        case (_, .appNotRunning): "To play, pause and show the track. Open the app to check access."
        default: "To play, pause and show the track. macOS asks the first time you use it."
        }
    }

    @ViewBuilder private func control(_ kind: PermissionKind) -> some View {
        switch status[kind] {
        case .granted: allowed
        case .denied: Button("Open Settings") { openURL(SystemSettings.automation) }
        case .notAsked: ask(kind)
        // A app auxiliar dos Atalhos abre sozinha; as de música só o utilizador as abre.
        case .appNotRunning: if kind == .automationShortcuts { ask(kind) }
        case nil: EmptyView()
        }
    }

    private func ask(_ kind: PermissionKind) -> some View {
        Button("Continue…") { Task { status[kind] = await model.requestPermission(kind) } }
    }

    private func refresh() async {
        calendars = EKEventStore.authorizationStatus(for: .event)
        reminders = EKEventStore.authorizationStatus(for: .reminder)
        for kind in kinds { status[kind] = await model.mac.permission(kind) }
    }
}

private extension PermissionKind {
    var symbol: String { self == .automationShortcuts ? "square.stack.3d.up" : "music.note" }
    var appName: LocalizedStringKey {
        switch self {
        case .automationShortcuts: "Shortcuts"
        case .automationMusic: "Music"
        case .automationSpotify: "Spotify"
        }
    }
}
