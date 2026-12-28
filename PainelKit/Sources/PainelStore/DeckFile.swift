import Foundation
import PainelModel

/// Problema de gravação que o utilizador deve conhecer.
public enum DeckStorageIssue: LocalizedError, Equatable, Sendable {
    case recoveredFromBackup, startedOver, newerVersion, saveFailed(String)

    public var errorDescription: String? {
        switch self {
        case .recoveredFromBackup: String(localized: "Your panel file was damaged. The last good copy was restored.", bundle: .module)
        case .startedOver: String(localized: "Your panel file was damaged and there was no good copy. A new panel was created; the damaged file was kept.", bundle: .module)
        case .newerVersion: String(localized: "Your panel was saved by a newer version of the app. Update the app to open it. The file was kept.", bundle: .module)
        case .saveFailed(let reason): String(localized: "Your changes could not be saved. \(reason)", bundle: .module)
        }
    }
}

/// `deck.json` e a gravação anterior, `deck-backup.json`. Os ficheiros que não se conseguem abrir são postos de lado, nunca apagados.
final class DeckFile: Sendable {
    private let directory: URL
    private let queue = DispatchQueue(label: "painel.deck-file", qos: .utility)
    private var main: URL { directory.appending(path: "deck.json") }
    private var backup: URL { directory.appending(path: "deck-backup.json") }
    private var newer: URL { directory.appending(path: "deck-newer.json") }
    private var beforeJoining: URL { directory.appending(path: "deck-before-joining.json") }

    init(directory: URL) { self.directory = directory }

    private enum Content { case missing, damaged, newer, deck(Deck) }
    private struct Header: Decodable { var schema: Int }

    /// `nil` = não há painel para abrir.
    func load() -> (deck: Deck?, issue: DeckStorageIssue?) {
        switch read(main) {
        case .deck(let deck):
            // A app já foi atualizada: junta o painel que a versão anterior não sabia abrir.
            guard case .deck(let kept) = read(newer) else { return (deck, nil) }
            let joined = deck.joined(with: DeckChange(kept))
            if (try? write(joined)) != nil { try? FileManager.default.removeItem(at: newer) }
            return (joined, nil)
        case .newer:
            setAside(main, as: newer.lastPathComponent)
            return (nil, .newerVersion)
        case .missing:
            // Falta só o principal: a gravação foi interrompida entre os dois passos e a cópia é a última versão.
            switch read(backup) {
            case .deck(let deck): return (deck.aheadOfLostEdits, nil)
            case .missing: return (nil, nil)
            case .newer, .damaged: return (nil, .startedOver)
            }
        case .damaged:
            setAside(main, as: "deck-damaged.json")
            if case .deck(let deck) = read(backup) { return (deck.aheadOfLostEdits, .recoveredFromBackup) }
            return (nil, .startedOver)
        }
    }

    func save(_ deck: Deck, completion: @escaping @Sendable ((any Error)?) -> Void) {
        queue.async {
            do { try self.write(deck); completion(nil) } catch { completion(error) }
        }
    }

    /// Espera pelas gravações em curso e grava já.
    func saveAndWait(_ deck: Deck?) throws {
        try queue.sync { if let deck { try write(deck) } }
    }

    func loadBeforeJoining() -> Deck? {
        if case .deck(let deck) = read(beforeJoining) { deck } else { nil }
    }

    func saveBeforeJoining(_ deck: Deck) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(deck).write(to: beforeJoining, options: .atomic)
    }

    func removeBeforeJoining() { try? FileManager.default.removeItem(at: beforeJoining) }

    private func read(_ url: URL) -> Content {
        let data: Data
        do { data = try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile { return .missing } catch { return .damaged }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { return .damaged }
        if header.schema > Deck.currentSchema { return .newer }
        guard header.schema == Deck.currentSchema, let deck = try? decoder.decode(Deck.self, from: data) else { return .damaged }
        return .deck(deck.normalized)
    }

    private func write(_ deck: Deck) throws {
        let files = FileManager.default, new = directory.appending(path: "deck-new.json")
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(deck).write(to: new, options: .atomic)
        if files.fileExists(atPath: main.path) {
            try? files.removeItem(at: backup)
            try files.moveItem(at: main, to: backup)
        }
        try files.moveItem(at: new, to: main)
    }

    private func setAside(_ url: URL, as name: String) {
        let destination = directory.appending(path: name)
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.moveItem(at: url, to: destination)
    }
}

private extension Deck {
    /// O outro aparelho pode ter edições que esta cópia perdeu: o relógio salta para as novas lhes ganharem.
    /// O salto fica numa marca de apagado sem dono, para se manter depois de fechar a app.
    var aheadOfLostEdits: Deck {
        var deck = self
        deck.tombstones[StarterDeck.clockMark] = Stamp(counter: min(highestCounter + 1_000_000, Stamp.maxCounter), device: StarterDeck.device)
        return deck
    }
}
