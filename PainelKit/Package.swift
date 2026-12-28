// swift-tools-version: 6.2
import Foundation
import PackageDescription

let package = Package(
    name: "PainelKit",
    defaultLocalization: "en",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "PainelKit", targets: ["PainelModel", "PainelLink", "PainelStore", "PainelThemes", "PainelPanel", "PainelWidgets", "PainelEditor"]),
        .library(name: "PainelMacActions", targets: ["PainelMacActions"]),
    ],
    targets: [
        .target(name: "PainelModel"),
        .target(name: "PainelLink", dependencies: ["PainelModel"], resources: [.process("Resources")]),
        .target(name: "PainelStore", dependencies: ["PainelModel"], resources: [.process("Resources")]),
        .target(name: "PainelMacActions", dependencies: ["PainelModel"]),
        .target(name: "PainelThemes", dependencies: ["PainelModel"], resources: [.process("Resources")]),
        .target(name: "PainelWidgets", dependencies: ["PainelModel", "PainelThemes"], resources: [.process("Resources")]),
        .target(name: "PainelPanel", dependencies: ["PainelModel", "PainelThemes", "PainelWidgets", "PainelStore"], resources: [.process("Resources")]),
        .target(name: "PainelEditor", dependencies: ["PainelModel", "PainelThemes", "PainelWidgets", "PainelStore", "PainelPanel"], resources: [.process("Resources")]),
    ] + ["Model", "Link", "Store", "MacActions", "Themes", "Widgets", "Panel", "Editor"].map {
        .testTarget(name: "Painel\($0)Tests", dependencies: [.init(stringLiteral: "Painel\($0)")])
    },
    swiftLanguageModes: [.v6]
)

// A pasta é sincronizada entre equipamentos: os duplicados que a sincronização cria não entram na compilação.
for target in package.targets {
    let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: target.isTest ? "Tests" : "Sources").appending(path: target.name)
    let files = FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String } ?? []
    target.exclude += files.filter { $0.contains(".sync-conflict-") }
}
