#if os(macOS)
import AppKit
import IOKit.pwr_mgt
import PainelModel

enum WorkspaceEvent: Sendable {
    case frontApp(MacApp?)
    case terminated(bundleID: String)
    case player(PlayerNotice)
}

@MainActor protocol Workspace: AnyObject {
    var frontApp: MacApp? { get }
    func isRunning(_ bundleID: String) -> Bool
    func appURL(_ bundleID: String) -> URL?
    func openApp(at url: URL, inBackground: Bool) async -> Bool
    func open(_ url: URL) async -> Bool
    func copy(_ text: String) -> Bool
    func observe(_ handler: @escaping @MainActor (WorkspaceEvent) -> Void)
    func stopObserving()
}

@MainActor final class SystemWorkspace: Workspace {
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    var frontApp: MacApp? { NSWorkspace.shared.frontmostApplication.flatMap(MacApp.init) }
    func isRunning(_ bundleID: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
    func appURL(_ bundleID: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    func openApp(at url: URL, inBackground: Bool) async -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = !inBackground
        configuration.addsToRecentItems = false
        return (try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)) != nil
    }

    func open(_ url: URL) async -> Bool {
        (try? await NSWorkspace.shared.open(url, configuration: .init())) != nil
    }

    func copy(_ text: String) -> Bool {
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
    }

    func observe(_ handler: @escaping @MainActor (WorkspaceEvent) -> Void) {
        stopObserving()
        let workspace = NSWorkspace.shared.notificationCenter
        add(workspace, NSWorkspace.didActivateApplicationNotification, to: handler) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            return .frontApp(app.flatMap(MacApp.init))
        }
        add(workspace, NSWorkspace.didTerminateApplicationNotification, to: handler) { note in
            (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier.map { .terminated(bundleID: $0) }
        }
        for player in Player.allCases {
            add(DistributedNotificationCenter.default(), player.notification, to: handler) { note in
                PlayerNotice(player: player, info: note.userInfo).map { .player($0) }
            }
        }
    }

    func stopObserving() {
        for o in observers { o.center.removeObserver(o.token) }
        observers = []
    }

    private func add(_ center: NotificationCenter, _ name: Notification.Name, to handler: @escaping @MainActor (WorkspaceEvent) -> Void,
                     _ event: @escaping @Sendable (Notification) -> WorkspaceEvent?) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { note in
            guard let event = event(note) else { return }
            MainActor.assumeIsolated { handler(event) }
        }
        observers.append((center, token))
    }
}

extension MacApp {
    init?(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier else { return nil }
        self.init(bundleID: id, name: app.localizedName ?? id)
    }
}

@MainActor protocol PowerAssertion: AnyObject {
    func hold() -> Bool
    func release()
}

/// Impede o ecrã e o Mac de adormecerem por inatividade.
@MainActor final class SystemPowerAssertion: PowerAssertion {
    private var id: IOPMAssertionID?

    func hold() -> Bool {
        guard id == nil else { return true }
        // Este nome aparece no Monitor de Atividade: usa-se o da app.
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ProcessInfo.processInfo.processName
        var new = IOPMAssertionID(0)
        guard IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), name as CFString, &new) == kIOReturnSuccess else { return false }
        id = new
        return true
    }

    func release() {
        if let id { IOPMAssertionRelease(id) }
        id = nil
    }
}
#endif
