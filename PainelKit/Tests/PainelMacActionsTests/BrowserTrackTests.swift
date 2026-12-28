import Foundation
import PainelModel
import Testing
@testable import PainelMacActions

@MainActor @Suite struct BrowserTrackTests {
    private func track(_ player: String, _ isPlaying: Bool) -> NowPlaying { NowPlaying(title: player, artist: "", isPlaying: isPlaying, playerBundleID: player) }

    @Test func browserTrackIsShownAndControlled() async {
        let rig = Rig()
        var sent: [MediaCommand] = []
        rig.mac.browserCommand = { sent.append($0); return true }
        rig.mac.setBrowserTrack(track("com.google.Chrome", true))
        #expect(rig.mac.state.nowPlaying?.title == "com.google.Chrome")
        #expect(await rig.mac.perform(.media(.playPause)) == .done && sent == [.playPause])
        rig.mac.setBrowserTrack(nil)
        #expect(rig.mac.state.nowPlaying == nil)
        _ = await rig.mac.perform(.media(.next))
        #expect(sent == [.playPause], "sem faixa no navegador, o comando vai para as apps de música")
    }
}
