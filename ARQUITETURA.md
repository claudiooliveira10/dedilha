# Arquitetura — Dedilha (nome interno: Painel)

O nome visível vive num só sítio (`APP_DISPLAY_NAME` em `project.yml`); em código usa-se sempre `Bundle.main` ou `Painel*`.
Bundle ID: `pt.cooptec.painel`, igual em iPad e Mac. Mínimo: iPadOS 17.0 e macOS 14.0 (por causa de `@Observable`): API mais recente só com `#available`; os equivalentes estão em `PainelThemes/OlderSystems.swift` e `PainelModel/Changes.swift`.
Swift 6, SwiftUI, `@Observable`, sem dependências externas. Grátis: nada de compras, contas, anúncios, telemetria ou bloqueios "Pro".

## Regras de produto
- App Store com sandbox. PROIBIDO: simular teclado (CGEvent), Acessibilidade, MediaRemote, APIs privadas (incluindo SPAKE2+ em Security.tbd), temporary-exception, lançar processos (`Process`).
- O iPad é útil sem Mac: relógios, temporizadores, meteorologia, notas, fotografias, editor de temas e modo de demonstração.
- Nunca mostrar sucesso que não aconteceu. Um toque sem ligação diz que não há ligação. Erros dizem a causa e o que fazer.
- Textos em inglês (base) e português europeu, em `Localizable.xcstrings` de cada módulo. Frases curtas, sem jargão.
- Acessibilidade: VoiceOver, Dynamic Type, Reduzir Movimento, Aumentar Contraste, Diferenciar Sem Cor. As definições do aparelho ganham ao tema.
- O tema pinta só o painel (e a pré-visualização). Menus, definições e editores usam componentes de sistema.

## Módulos
| Módulo | Conteúdo |
|---|---|
| PainelModel | Contrato comum. Congelado: pedir alteração no relatório, ou acrescentar só o indispensável e compatível, anotando aqui no fim |
| PainelLink | Identidade, Bonjour, TLS 1.3 mútuo com chaves fixadas, emparelhamento, canal de `LinkMessage` |
| PainelStore | `DeckStore`, junção, gravação, imagens, exportar/importar, painel inicial e de demonstração |
| PainelMacActions | Só macOS: executar ações, estado do Mac, catálogo de apps e atalhos |
| PainelThemes | Catálogo de 90 temas, resolução, fundos, teclas, sons |
| PainelWidgets | Os widgets e o seu ambiente de dados |
| PainelPanel | Grelha, tecla, páginas, arrastar e redimensionar |
| PainelEditor | Inspetores, escolha de ícone/ação/widget, galeria e editor de temas |
| App/iPad, App/Mac | Aplicações |
| App/project.yml, App/Config, App/Scripts, App/Shared | Projeto XcodeGen, permissões, ícones, privacidade |

## Interface pública entre módulos (assinaturas a respeitar)
```swift
// PainelLink — tudo @MainActor @Observable salvo indicação
public final class DeviceIdentityStore { public init(service: String) ; public func info(name: String) throws -> PeerInfo }
public struct TrustedPeer: Codable, Sendable, Identifiable, Hashable { public var id: DeviceID; public var name: String; public var lastSeen: Date }
public enum LinkProblem: Sendable, Equatable { case localNetworkDenied, macNotFound, notTrusted, versionMismatch, network(String) }
public enum LinkStatus: Sendable, Equatable { case idle, searching, connecting(name: String), connected(PeerInfo), problem(LinkProblem) }
public protocol LinkSession: AnyObject { var status: LinkStatus { get }; var trusted: [TrustedPeer] { get }
  func send(_ m: LinkMessage); func messages() -> AsyncStream<LinkMessage>; func start(); func stop(); func forget(_ id: DeviceID) }
public final class MacHost: LinkSession   // init(identity:name:) ; var pairing: HostPairing? ; func beginPairing() ; func approve() ; func reject()
public final class PadClient: LinkSession // init(identity:name:) ; var discovered: [DiscoveredMac] ; func connect(_:) ; func pair(qr: String) ; func pairWithCode(_ mac: DiscoveredMac) ; func confirmCode() ; func cancelPairing()

// PainelStore
@MainActor @Observable public final class DeckStore {
  public private(set) var deck: Deck; public let device: DeviceID
  public init(directory: URL, device: DeviceID)               // carrega, ou cria o painel inicial
  public var onLocalChange: ((DeckChange) -> Void)?
  public func apply(_ change: DeckChange); public func merge(_ other: Deck)
  public func upsert(_ page: Page); public func upsert(_ tile: Tile); public func upsert(_ theme: CustomTheme); public func setAppearance(_ a: Appearance)
  public func deletePage(_ id: UUID); public func deleteTile(_ id: UUID); public func deleteTheme(_ id: UUID)
  public func tiles(on page: UUID) -> [Tile]; public func rootPages() -> [Page]; public func freeFrame(on page: UUID, width: Int, height: Int) -> GridFrame?
  public func undo(); public func redo(); public var canUndo: Bool { get }; public var canRedo: Bool { get }
  public func exportData() throws -> Data; public func importData(_ d: Data) throws }
public final class AssetStore: Sendable { public init(directory: URL); public func store(imageData: Data) throws -> String; public func data(for key: AssetKey) -> Data?; public func save(_ d: Data, for key: AssetKey) throws }

// PainelMacActions
@MainActor @Observable public final class MacController { public init(); public private(set) var state: MacState
  public func start(); public func stop(); public func perform(_ a: DeckAction) async -> ActionOutcome
  public func catalog() async -> (apps: [MacApp], shortcuts: [String]); public func icon(bundleID: String, size: Int) -> Data? }

// PainelThemes
public struct ThemeCatalog: Sendable { public static let shared: ThemeCatalog; public let themes: [Theme]; public let families: [ThemeFamily]; public func theme(id: String) -> Theme? }
public struct ResolvedTheme: Equatable, Sendable { public let theme: Theme; /* cores e medidas prontas a desenhar */ }
public func resolveTheme(_ s: ThemeSelection, custom: [CustomTheme], scheme: ColorScheme, increasedContrast: Bool) -> ResolvedTheme
extension EnvironmentValues { public var panelTheme: ResolvedTheme }
public struct PanelBackground: View { public init() }                    // lê panelTheme
public struct KeyButtonStyle: ButtonStyle { public init(tint: String?, isOn: Bool, status: KeyStatus) }
public struct TileSurface: ViewModifier                                  // superfície para widgets
@MainActor public final class KeyFeedback { public static let shared: KeyFeedback; public func press(_ t: ResolvedTheme, _ o: ThemeOverrides) }

// PainelWidgets
@MainActor @Observable public final class WidgetData { public var mac: MacState?; public var isConnected: Bool; public var perform: (DeckAction) -> Void; public var assets: (AssetKey) -> Data? }
public struct WidgetView: View { public init(tile: WidgetTile, size: GridFrame) }   // usa @Environment(WidgetData.self)
public extension WidgetKind { var title: LocalizedStringResource; var symbol: String; var needsMac: Bool; var defaultSize: (width: Int, height: Int); var editableOptions: [String] }

// PainelPanel
public struct PanelView: View { public init(store: DeckStore, page: Binding<UUID>, isEditing: Binding<Bool>, selection: Binding<UUID?>, outcomes: [UUID: ActionOutcome], perform: @escaping (Tile, DeckAction) -> Void) }
public struct TileIconView: View { public init(icon: TileIcon, assets: @escaping (AssetKey) -> Data?) }

// PainelEditor
public struct TileInspector: View { public init(store: DeckStore, tileID: UUID, catalog: MacCatalog) }
public struct PageInspector: View { public init(store: DeckStore, pageID: UUID, catalog: MacCatalog) }
public struct AddTileView: View { public init(store: DeckStore, pageID: UUID, catalog: MacCatalog) }
public struct ThemeGallery: View { public init(store: DeckStore, target: ThemeTarget) }   // .pad ou .mac
@MainActor @Observable public final class MacCatalog { public var apps: [MacApp]; public var shortcuts: [String]; public var refresh: () -> Void }
```
Assinaturas podem ganhar parâmetros com valor por omissão; nunca perder nem mudar os existentes.

## Correções obrigatórias vindas do controlo de qualidade
- Movimento `inverte`: ao premir, TODO o conteúdo da tecla passa à cor da tecla.
- Sobre o fundo do painel só se escreve com `textOnBackground` (nunca text2, acento ou cores de estado).
- Teclas sem contorno visível têm de se distinguir pela sombra; com Aumentar Contraste, contorno de 3:1 contra fundo, desenho do fundo e tecla, e texto secundário igual ao principal. O resto do tema (desenho, material, costuras) mantém-se: não voltar a simplificá-lo, porque deixa o iPad diferente do Mac.
- O tema segue o sistema por omissão. O iPad não vibra: não prometer vibração.
- No iPad, erro TLS em `.waiting` é final. "Ligado" só depois de `welcome`.
- Aceleradores: atalhos lentos ficam `running`; só há `timedOut` após prazo longo.

## Compilar
- Nunca criar artefactos dentro da pasta do projeto. `swift build/test --scratch-path <SCRATCH>/spm`; `xcodebuild -derivedDataPath <SCRATCH>/dd` só com o bloqueio de `Scripts/with-lock.sh`.
- Disco quase cheio: parar e avisar se `df` der menos de 5 GB livres. Apagar o próprio scratch no fim.
- Só `swift build --target <Módulo>` e `swift test --filter <Módulo>Tests`; cada comando com limite de tempo, em cerca de um minuto.

## Acrescentos ao contrato
- `PanelView` precisa de `WidgetData` e de `panelTheme` no ambiente (sem `WidgetData` rebenta). No Mac, o painel próprio usa `isConnected = true`.
- Antes de cada `perform`, a app retira a entrada desse mosaico de `outcomes`; senão um resultado igual repetido não aparece.
- A app fornece `MacCatalog.image`, `storeImage` (`AssetStore.store`) e `requestShortcutsAccess`; sem `storeImage` não há imagens próprias.
- `TileInspector` e `PageInspector` são `Form` simples; `AddTileView` e `ThemeGallery` já trazem `NavigationStack`.
- A pesquisa de cidade envia o texto escrito ao Open-Meteo: a política de privacidade tem de o dizer.
- PainelLink também expõe: `PadClient.pairing` (`PadPairing`), `HostPairing.step/qr/expiresAt`, `beginPairing(method:)` (`.qr` por omissão), `PairingFailure.message`, `LinkProblem.title/advice`, `linkServiceType` (`_painel._tcp`, igual nos dois `Info.plist`). `trusted` já vem preenchido antes de `start()`.
- `messages()` começa cada ligação com `hello` (Mac) ou `welcome` (iPad): é aí que se envia o painel. `DeckStore(device:)` recebe `identity.info(name:).device`.
- `ActionOutcome.running` pode ser o último resultado (atalho aberto na app Atalhos): o painel apaga-o ao fim de dois minutos, sem dizer "feito". Pode haver mais de um `outcome` por pedido.
- Se a ligação cair depois de um `perform`, o iPad diz `notConnected` embora o Mac o possa ter executado; nunca se repete sozinho.
- `importData` substitui o painel todo (anulável). Ler sempre `tiles(on:)`, `rootPages()` e `childPages(of:)`, nunca `deck.tiles` para desenhar.
- `WidgetView` aceita `id:`; sem ele, dois temporizadores com o mesmo nome partilham a contagem. Os temporizadores são de cada aparelho.
- Acrescentar um caso a um enum do modelo obriga a subir `Deck.currentSchema` e `PeerInfo.currentProtocol` depois do lançamento.
- As duas apps têm o mesmo nome de processo: nunca usar `pkill -x Dedilha` nem `pgrep -x`; escolher pelo caminho completo.
- `Tile.placeStamp` marca o lugar (página e posição) e `stamp` só o conteúdo; juntam-se em separado. Ficheiros antigos usam o `stamp` nos dois.
- `DeckStore` também expõe `keepCopyBeforeJoining/restoreCopyBeforeJoining/hasCopyBeforeJoining` (ficheiro `deck-before-joining.json`), `missingImages()`, `isStarterTitle(_:)` e `standalonePageID`. Limites: 200 páginas, 300 teclas por página, 100 linhas.
- `MacController`: `confirmURL` devolve `AddressAnswer` (não, uma vez, sempre); `allowedSchemes`, `isSampling`, `renderIcon`, `setAIUsage`, `setBrowserTrack` e `browserCommand`. `MacHost.hasSeveralPads`. Saiu `PairingFailure.tooManyAttempts`.
- `PanelView` aceita `showInspector` e `connectMac`; `PageInspector` aceita `onAddPage`.
- **Uso de IA:** `AIUsageSource` (Mac) guarda marcadores das pastas escolhidas e só as lê enquanto houver um widget `aiUsage`, a cada 3 segundos; só volta a ler um ficheiro quando a data dele muda (`AIUsageReader.lastChange`). Nunca usar credenciais dos serviços.
- **Navegador:** a extensão em `Extensao/` liga a `BrowserBridge` (127.0.0.1:47615), que só aceita a origem dessa extensão. O identificador vem da `key` do `manifest.json`: se a Chrome Web Store der outro, mudar `BrowserBridge.origin`.
- **Apps do iPad:** `DeckAction.openOnPad(address:name:)` é resolvida pelo `PanelView` com `openURL`, sem o Mac; no Mac só mostra um aviso. A lista está em `PainelEditor/PadApps.swift`. `canOpenURL` deu "não" para apps instaladas nos testes: tenta-se abrir e avisa-se se falhar.
- **Uso de IA em direto:** `AIUsageSource.ask()` corre `uso-ia.sh` com `NSUserUnixTask`, que só aceita scripts da pasta Application Scripts da app, posta lá pela pessoa. Não é `Process`, que continua proibido. As respostas leem-se em `AIUsageReader.claudeAnswer` e `codexAnswer`; ganha a leitura mais recente entre a resposta e os ficheiros. Sem resposta, fica o valor anterior com a sua hora.
