import AppKit
import Observation
import PainelMacActions
import PainelModel

/// Pastas que a pessoa escolheu para os limites de IA. A app só as lê, e só enquanto houver um widget que os mostre.
@MainActor @Observable final class AIUsageSource {
    private(set) var folders: [AIUsage.Service: URL] = [:]
    private(set) var latest: [AIUsage.Service: AIUsage] = [:]
    /// Minutos entre perguntas aos serviços; 0 desliga e ficam só os ficheiros.
    private(set) var minutes: Int
    private(set) var isAsking = false
    @ObservationIgnored private var live: [AIUsage.Service: AIUsage] = [:]
    @ObservationIgnored private var changes: [AIUsage.Service: Date] = [:]
    @ObservationIgnored private let defaults = UserDefaults.standard

    /// Escreve só os limites; um começo de sessão ainda sem limites não apaga os anteriores.
    static let claudeCommand = #"d=~/.claude/dedilha; mkdir -p $d; jq -ce 'select(.rate_limits)|{rate_limits}' >$d/novo && mv $d/novo $d/limites.json; true"#

    static let choices = [1, 2, 5, 10, 15, 30]
    private static let minutesKey = "aiUsageMinutes"

    init() {
        minutes = defaults.object(forKey: Self.minutesKey) as? Int ?? 2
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
        guard !folders.isEmpty || !live.isEmpty else { latest = [:]; return nil }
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
            found[service] = usage ?? known
            changes[service] = change
        }
        found = found.filter { folders[$0.key] != nil }
        // Vale a leitura mais recente, venha do serviço ou dos ficheiros.
        latest = found.merging(live) { $0.readAt > $1.readAt ? $0 : $1 }
        return AIUsage.Service.allCases.compactMap { latest[$0] }
    }

    // MARK: Perguntar aos serviços

    func setMinutes(_ value: Int) {
        minutes = value
        defaults.set(value, forKey: Self.minutesKey)
        if value == 0 { live = [:] }
    }

    /// O sistema só deixa uma app da sandbox correr os scripts que a pessoa puser nesta pasta.
    private static var script: URL? { try? FileManager.default.url(for: .applicationScriptsDirectory, in: .userDomainMask, appropriateFor: nil, create: false).appending(path: "uso-ia.sh") }
    var hasScript: Bool { Self.script.map { FileManager.default.isExecutableFile(atPath: $0.path) } ?? false }

    /// Pergunta ao Claude Code e ao Codex, que respondem sem gastar tokens. Quem não responder fica com o valor anterior.
    func ask() async {
        guard minutes > 0, hasScript, !isAsking, let script = Self.script else { return }
        isAsking = true
        defer { isAsking = false }
        async let claude = Self.run(script, "claude")
        async let codex = Self.run(script, "codex")
        let answers = await [AIUsageReader.claudeAnswer(claude, at: .now), AIUsageReader.codexAnswer(codex, at: .now)]
        guard minutes > 0 else { return }
        for case let usage? in answers { live[usage.service] = usage }
    }

    private nonisolated static func run(_ script: URL, _ service: String) async -> String {
        guard let task = try? NSUserUnixTask(url: script) else { return "" }
        let pipe = Pipe()
        task.standardOutput = pipe.fileHandleForWriting
        // As respostas têm poucos KB e cabem no canal; lê-se quando o script acaba.
        do { try await task.execute(withArguments: [service]) } catch { return "" }
        try? pipe.fileHandleForWriting.close()
        return String(decoding: (try? pipe.fileHandleForReading.readToEnd()) ?? Data(), as: UTF8.self)
    }

    /// Comando para o Terminal que guarda o script.
    static let installCommand = """
        d="$HOME/Library/Application Scripts/\(Bundle.main.bundleIdentifier ?? "")"; mkdir -p "$d"; cat > "$d/uso-ia.sh" <<'FIM'
        \(scriptText)
        FIM
        chmod 700 "$d/uso-ia.sh"
        """

    private static let scriptText = #"""
        #!/bin/sh
        # Dedilha: pergunta ao Claude Code ou ao Codex quanto do limite ja se usou.
        # Nao envia conversas, nao le credenciais e nao gasta tokens.
        USER=$(id -un); HOME=$(eval echo "~$USER"); export USER HOME
        PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"; export PATH
        cd "${TMPDIR:-/tmp}" || exit 1
        limited() { perl -e 'alarm 30; exec @ARGV or exit 127' "$@"; }
        case "$1" in
        claude)
          limited claude -p /usage --safe-mode --no-session-persistence </dev/null 2>/dev/null | grep -iE '^Current |last-known' ;;
        codex)
          app=$(command -v codex) || for app in /Applications/Codex.app/Contents/Resources/codex /Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex; do [ -x "$app" ] && break; done
          [ -x "$app" ] || exit 0
          { printf '%s\n' '{"id":1,"method":"initialize","params":{"clientInfo":{"name":"dedilha","version":"1.0"}}}' '{"method":"initialized"}' '{"id":2,"method":"account/rateLimits/read"}'; sleep 8; } |
            limited "$app" app-server 2>/dev/null | grep '"id":2,' ;;
        esac
        exit 0
        """#

    // MARK: Pastas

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
        latest[service] = live[service]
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
