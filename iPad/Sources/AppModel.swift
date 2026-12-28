import Foundation
import Observation
import PainelEditor
import PainelLink
import PainelModel
import PainelStore
import PainelWidgets
import UIKit

@MainActor @Observable final class AppModel {
    enum Sheet: Identifiable {
        case welcome, pairing, connection, settings, themes, addTile
        var id: Self { self }
    }

    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""

    let preferences = Preferences()
    let panel: PanelSession
    let link: MacLink
    var sheet: Sheet?
    private(set) var demo: DemoMac?

    /// O painel que está no ecrã.
    var session: PanelSession { demo?.session ?? panel }

    init() {
        let folder = URL.applicationSupportDirectory.appending(path: "Painel")
        let assets = AssetStore(directory: folder.appending(path: "Imagens"))
        let identity = DeviceIdentityStore(service: "pt.cooptec.painel")
        let name = UIDevice.current.name
        // Sem identidade não há ligação, e o cliente diz porquê; o painel local continua a funcionar.
        let device = (try? identity.info(name: name))?.device ?? UUID()
        let store = DeckStore(directory: folder, device: device, assets: assets)
        let preferences = preferences
        panel = PanelSession(store: store, data: WidgetData(), catalog: MacCatalog(), page: preferences.lastPage)
        panel.pageChanged = { preferences.lastPage = $0 }
        link = MacLink(client: PadClient(identity: identity, name: name), panel: panel, assets: assets, preferences: preferences)
        if !preferences.sawWelcome { sheet = .welcome }
    }

    func startDemo() {
        panel.isEditing = false
        demo = DemoMac()
        finishWelcome()
    }

    func leaveDemo() { demo = nil }

    /// Sem Mac, abre na página que funciona toda sozinha, se ela ainda existir.
    func useWithoutMac() {
        if panel.store.rootPages().contains(where: { $0.id == DeckStore.standalonePageID }) { panel.page = DeckStore.standalonePageID }
        finishWelcome()
    }

    /// Nunca se emparelhou um Mac: não há ligação para verificar, há uma por fazer.
    var needsFirstMac: Bool { demo == nil && link.client.trusted.isEmpty }

    func finishWelcome(then next: Sheet? = nil) {
        preferences.sawWelcome = true
        sheet = next
    }

    /// Som das teclas deste iPad e, com os temas ligados, também do Mac.
    var hasKeySounds: Bool {
        get { session.store.deck.appearance.pad.overrides.soundEnabled }
        set {
            var appearance = session.store.deck.appearance
            appearance.pad.overrides.soundEnabled = newValue
            if appearance.linked { appearance.mac.overrides.soundEnabled = newValue }
            session.store.setAppearance(appearance)
        }
    }

    /// Com o painel à vista, o ecrã não se apaga sozinho, se o utilizador o quiser.
    var keepsScreenOn: Bool {
        switch preferences.keepAwake {
        case .never: false
        case .whileConnected: link.client.status.isConnected
        case .always: true
        }
    }
}
