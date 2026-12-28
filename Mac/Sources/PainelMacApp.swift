import AppKit
import PainelEditor
import SwiftUI

@main
struct PainelMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    private var model: AppModel { delegate.model }

    var body: some Scene {
        MenuBarExtra {
            MenuPopover(model: model)
        } label: {
            MenuBarIcon(model: model)
        }
        .menuBarExtraStyle(.window)

        Window(AppInfo.name, id: WindowID.main.rawValue) {
            MainWindow(model: model).modifier(WindowPresence(model: model, id: .main))
        }
        .defaultSize(width: 1_040, height: 720)
        .defaultLaunchBehavior(.suppressed)
        .commands { PanelCommands(model: model) }

        Window("Themes", id: WindowID.themes.rawValue) {
            ThemeGallery(store: model.store, target: .mac).modifier(WindowPresence(model: model, id: .themes))
        }
        .defaultSize(width: 900, height: 700)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Window("Pair iPad", id: WindowID.pairing.rawValue) {
            PairingView(model: model).modifier(WindowPresence(model: model, id: .pairing))
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Window("Welcome", id: WindowID.welcome.rawValue) {
            WelcomeView(model: model).modifier(WindowPresence(model: model, id: .welcome))
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Settings {
            SettingsView(model: model).modifier(WindowPresence(model: model, id: .settings))
        }
    }
}

enum WindowID: String { case main, themes, pairing, welcome, settings }

enum AppInfo {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ProcessInfo.processInfo.processName
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        if model.isFirstLaunch {
            model.show(.welcome)
        } else if !Self.wasOpenedAtLogin {
            model.show(.main)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { model.show(.main) }
        return hasVisibleWindows
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { model.stop() }

    /// Ao iniciar sessão a app fica só na barra de menus.
    private static var wasOpenedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}

/// Também entrega ao modelo a ação que abre janelas: é a única vista que existe sempre.
private struct MenuBarIcon: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: model.isPadConnected ? "square.grid.2x2.fill" : "square.grid.2x2")
            .accessibilityLabel(AppInfo.name)
            .onAppear { model.openWindow = openWindow }
    }
}

/// Com uma janela aberta, a app aparece na Dock e tem menus; sem janelas, vive só na barra de menus.
struct WindowPresence: ViewModifier {
    let model: AppModel
    let id: WindowID

    func body(content: Content) -> some View {
        content
            .onAppear { model.windowOpened(id) }
            .onDisappear { model.windowClosed(id) }
    }
}
