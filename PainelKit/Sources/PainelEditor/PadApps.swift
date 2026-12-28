import Foundation
import PainelModel

/// Apps do iPad que se deixam abrir por outra app. O sistema não diz quais estão instaladas: se faltar, a tecla avisa.
struct PadApp: Identifiable, Hashable {
    let name: String, address: String, symbol: String
    /// A mesma app no Mac, de onde vem o ícone verdadeiro.
    var macID: String?
    var id: String { address }

    static var all: [PadApp] {
        [
            PadApp(name: "Safari", address: "x-web-search://", symbol: "safari", macID: "com.apple.Safari"),
            PadApp(name: loc("Mail"), address: "message://", symbol: "envelope", macID: "com.apple.mail"),
            PadApp(name: loc("Calendar"), address: "calshow://", symbol: "calendar", macID: "com.apple.iCal"),
            PadApp(name: loc("Notes"), address: "mobilenotes://", symbol: "note.text", macID: "com.apple.Notes"),
            PadApp(name: loc("Reminders"), address: "x-apple-reminderkit://", symbol: "checklist", macID: "com.apple.reminders"),
            PadApp(name: loc("Messages"), address: "messages://", symbol: "message", macID: "com.apple.MobileSMS"),
            PadApp(name: "FaceTime", address: "facetime://", symbol: "video", macID: "com.apple.FaceTime"),
            PadApp(name: loc("Photos"), address: "photos-redirect://", symbol: "photo.on.rectangle", macID: "com.apple.Photos"),
            PadApp(name: loc("Files"), address: "shareddocuments://", symbol: "folder"),
            PadApp(name: loc("Maps"), address: "maps://", symbol: "map", macID: "com.apple.Maps"),
            PadApp(name: loc("Weather"), address: "weather://", symbol: "cloud.sun", macID: "com.apple.weather"),
            PadApp(name: loc("Music"), address: "music://", symbol: "music.note", macID: "com.apple.Music"),
            PadApp(name: loc("Podcasts"), address: "podcasts://", symbol: "mic.circle", macID: "com.apple.podcasts"),
            PadApp(name: "TV", address: "videos://", symbol: "tv", macID: "com.apple.TV"),
            PadApp(name: loc("Books"), address: "ibooks://", symbol: "book", macID: "com.apple.iBooksX"),
            PadApp(name: loc("Find My"), address: "findmy://", symbol: "location.circle", macID: "com.apple.findmy"),
            PadApp(name: loc("Shortcuts"), address: "shortcuts://", symbol: "square.stack.3d.up", macID: "com.apple.shortcuts"),
            PadApp(name: "App Store", address: "itms-apps://", symbol: "bag", macID: "com.apple.AppStore"),
            PadApp(name: "Chrome", address: "googlechrome://", symbol: "globe", macID: "com.google.Chrome"),
            PadApp(name: "YouTube", address: "youtube://", symbol: "play.rectangle"),
            PadApp(name: "YouTube Music", address: "youtubemusic://", symbol: "music.note.list"),
            PadApp(name: "Claude", address: "claude://", symbol: "sparkle", macID: "com.anthropic.claudefordesktop"),
            PadApp(name: "ChatGPT", address: "chatgpt://", symbol: "bubble.left.and.bubble.right", macID: "com.openai.chat"),
            PadApp(name: "WhatsApp", address: "whatsapp://", symbol: "phone.bubble", macID: "net.whatsapp.WhatsApp"),
            PadApp(name: "Spotify", address: "spotify://", symbol: "music.note", macID: "com.spotify.client"),
            PadApp(name: "Telegram", address: "tg://", symbol: "paperplane", macID: "ru.keepcoder.Telegram"),
            PadApp(name: "Slack", address: "slack://", symbol: "number", macID: "com.tinyspeck.slackmacgap"),
            PadApp(name: "Notion", address: "notion://", symbol: "doc.text", macID: "notion.id"),
            PadApp(name: "Zoom", address: "zoomus://", symbol: "video", macID: "us.zoom.xos"),
        ]
    }

    static func named(_ address: String) -> PadApp? { all.first { $0.address == address } }

    var action: DeckAction { .openOnPad(address: address, name: name) }

    @MainActor func icon(_ catalog: MacCatalog) -> TileIcon {
        if let macID, catalog.apps.contains(where: { $0.bundleID == macID }) { .app(bundleID: macID) } else { .symbol(symbol) }
    }
}
