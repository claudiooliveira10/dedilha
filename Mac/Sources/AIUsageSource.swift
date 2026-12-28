import AppKit
import Observation
import PainelMacActions
import PainelModel

/// Pastas que a pessoa escolheu para os limites de IA. A app só as lê, e só enquanto houver um widget que os mostre.
@MainActor @Observable final class AIUsageSource {
    private(set) var folders: [AIUsage.Service: URL] = [:]
    private(set) var latest: [AIUsage.Service: AIUsage] = [:]
    @ObservationIgnored private var changes: [AIUsage.Service: Date] = [:]
    @ObservationIgnored private let defaults = UserDefaults.standard

    /// Escreve só os limites; um começo de sessão ainda sem limites não apaga os anteriores.
    static let claudeCommand = #"d=~/.claude/dedilha; mkdir -p $d; jq -ce 'select(.rate_limits)|{rate_limits}' >$d/novo && mv $d/novo $d/limites.json; true"#

    init() {
        for service in AIUsage.Service.allCases {
            var isStale = false
            guard let saved = defaults.data(forKey: Self.key(service)),
                  let url = try? URL(resolvingBookmarkData: saved, options: .withSecurityScope, bookmarkDataIsStale: &isStale) else { continue }
            folders[service] = url
            if isStale { remember(url, for: service) }
        }
    }

    /// `nil` se nenhum serviço estiver ligado.
    func read() async -> [AIUsage]? {
        guard !folders.isEmpty else { latest = [:]; return nil }
        var found: [AIUsage.Service: AIUsage] = [:]
        for (service, folder) in folders {
            let known = latest[service], seen = changes[service]
            let (usage, change) = await Task.detached(priority: .utility) {
                let isOpen = folder.startAccessingSecurityScopedResource()
                defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
                let change = AIUsageReader.lastChange(service, in: folder)
                if let known, let change, change == seen { return (known as AIUsage?, change as Date?) }
                return (AIUsageReader.read(service, in: folder), change)
            }.value
            found[service] = usage ?? latest[service]
            changes[service] = change
        }
        latest = found.filter { folders[$0.key] != nil }
        return AIUsage.Service.allCases.compactMap { latest[$0] }
    }

    func choose(_ service: AIUsage.Service) async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.showsHiddenFiles = true
        panel.directoryURL = Self.home.appending(path: Self.path(service))
        panel.message = String(localized: "Choose the folder ~/\(Self.path(service))")
        panel.prompt = String(localized: "Use This Folder")
        guard await panel.answer() == .OK, let url = panel.url else { return }
        // Outra pasta poderia ter credenciais ou não ter limites nenhuns.
        guard url.standardizedFileURL.path().hasSuffix(Self.path(service) + "/") else {
            return await Dialog.tell(String(localized: "That isn’t the right folder"), String(localized: "Choose the folder ~/\(Self.path(service))"))
        }
        folders[service] = url
        remember(url, for: service)
    }

    func turnOff(_ service: AIUsage.Service) {
        folders[service] = nil
        latest[service] = nil
        defaults.removeObject(forKey: Self.key(service))
    }

    static func path(_ service: AIUsage.Service) -> String {
        switch service { case .claude: ".claude/dedilha"; case .codex: ".codex/sessions" }
    }

    private func remember(_ url: URL, for service: AIUsage.Service) {
        defaults.set(try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]), forKey: Self.key(service))
    }

    private static func key(_ service: AIUsage.Service) -> String { "aiUsageFolder." + service.rawValue }

    /// A pasta pessoal verdadeira: na sandbox, a do sistema aponta para o contentor da app.
    private static var home: URL { getpwuid(getuid()).map { URL(filePath: String(cString: $0.pointee.pw_dir)) } ?? .homeDirectory }
}
