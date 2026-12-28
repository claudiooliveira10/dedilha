#if os(macOS)
import AppKit
import CoreServices
import Foundation
import PainelModel
import Testing
@testable import PainelMacActions

@Suite struct ValidationTests {
    @Test(arguments: ["https://example.com/a?b=c", "HTTP://example.com", " https://example.com ", "mailto:a@example.com"])
    func opensWebAndMail(_ text: String) {
        guard case .open = Validation.url(text) else { Issue.record("recusado: \(text)"); return }
    }

    @Test(arguments: ["file:///etc/passwd", "FILE:///etc", "javascript:alert(1)", "JavaScript:alert(1)", "data:text/html,x", "https://", "http:relativo",
                      "example.com", "", "https://example.com/\u{0}", "https://a.com\njavascript:x", "https://a.com/" + String(repeating: "a", count: 9000)])
    func rejectsDangerousOrBroken(_ text: String) { #expect(Validation.url(text) == .reject) }

    @Test func otherSchemesNeedConfirmation() {
        #expect(Validation.url("zoommtg://zoom.us/join") == .confirm(URL(string: "zoommtg://zoom.us/join")!))
    }

    @Test func bundleIDs() {
        #expect(Validation.isBundleID("com.apple.Safari"))
        for bad in ["", "../../etc", "a b", "com.x\n", "com/x"] { #expect(!Validation.isBundleID(bad)) }
    }

    @Test func shortcutURLKeepsArgumentsInsideTheirFields() throws {
        let url = try #require(Validation.shortcutURL(name: "A & B=c#d?+é", input: "x&name=Outro +1"))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.absoluteString.hasPrefix("shortcuts://run-shortcut?"))
        #expect(!url.absoluteString.contains("+"))
        #expect(items == [.init(name: "name", value: "A & B=c#d?+é"), .init(name: "input", value: "text"), .init(name: "text", value: "x&name=Outro +1")])
    }
}

@MainActor @Suite struct AudioTests {
    @Test func stepsAlignToSixteenthsAndClamp() async {
        let rig = Rig(audio: FakeAudio(output: .init(volume: 0.52, muted: false)))
        #expect(await rig.mac.perform(.volume(.up)) == .done)
        #expect(rig.audio.devices[.output]?.volume == 9.0 / 16)
        #expect(await rig.mac.perform(.volume(.set(7))) == .done)
        #expect(rig.mac.state.volume == 1)
        #expect(await rig.mac.perform(.volume(.up)) == .done)
        #expect(rig.mac.state.volume == 1)
        #expect(await rig.mac.perform(.volume(.set(.nan))) == .failed(.unknown))
        #expect(rig.mac.state.volume == 1)
    }

    @Test func raisingUnmutesButLoweringDoesNot() async {
        let rig = Rig(audio: FakeAudio(output: .init(volume: 0.5, muted: true)))
        _ = await rig.mac.perform(.volume(.down))
        #expect(rig.mac.state.isMuted == true)
        _ = await rig.mac.perform(.volume(.up))
        #expect(rig.mac.state.isMuted == false)
    }

    @Test func microphoneWithoutMuteUsesVolumeAndRestoresIt() async {
        let rig = Rig(audio: FakeAudio(input: .init(volume: 0.8, muted: nil)))
        #expect(await rig.mac.perform(.toggleMicMute) == .done)
        #expect(rig.audio.devices[.input]?.volume == 0)
        #expect(rig.mac.state.isMicMuted == true)
        #expect(await rig.mac.perform(.toggleMicMute) == .done)
        #expect(rig.audio.devices[.input]?.volume == 0.8)
        #expect(rig.mac.state.isMicMuted == false)
    }

    @Test func fixedOrMissingDevicesSaySo() async {
        let rig = Rig(audio: FakeAudio(output: .init(volume: 1, muted: false, isFixed: true), input: nil))
        #expect(await rig.mac.perform(.volume(.down)) == .failed(.unsupportedDevice))
        #expect(await rig.mac.perform(.volume(.toggleMute)) == .failed(.unsupportedDevice))
        #expect(await rig.mac.perform(.toggleMicMute) == .failed(.unsupportedDevice))
        #expect(rig.mac.state.isMicMuted == nil)
    }

    @Test func followsChangesMadeOutsideTheApp() {
        let rig = Rig()
        rig.mac.start()
        #expect(rig.mac.state.volume == 0.5)
        rig.audio.devices[.output]?.volume = 0.25
        rig.audio.devices[.input]?.muted = true
        rig.audio.onChange?()
        #expect(rig.mac.state.volume == 0.25)
        #expect(rig.mac.state.isMicMuted == true)
        rig.mac.stop()
        #expect(rig.audio.onChange == nil)
    }
}

@MainActor @Suite struct ControllerTests {
    @Test func opensOnlyInstalledApps() async {
        let rig = Rig()
        rig.workspace.installed.insert("com.example.app")
        #expect(await rig.mac.perform(.openApp(bundleID: "com.example.app", name: "Outro nome")) == .done)
        #expect(await rig.mac.perform(.openApp(bundleID: "com.example.missing", name: "")) == .failed(.appNotFound))
        #expect(await rig.mac.perform(.openApp(bundleID: "../x", name: "")) == .failed(.appNotFound))
        #expect(await rig.mac.perform(.openScreenshotTool) == .failed(.appNotFound))
        #expect(rig.workspace.opened.count == 1)
        rig.workspace.openSucceeds = false
        #expect(await rig.mac.perform(.openApp(bundleID: "com.example.app", name: "")) == .failed(.unknown))
    }

    @Test func otherSchemesOpenOnlyAfterApproval() async {
        let rig = Rig(), action = DeckAction.openURL("things:///add")
        #expect(await rig.mac.perform(action) == .failed(.cancelled))
        rig.mac.confirmURL = { _ in .no }
        #expect(await rig.mac.perform(action) == .failed(.cancelled))
        #expect(rig.workspace.opened.isEmpty)
        rig.mac.confirmURL = { _ in .once }
        #expect(await rig.mac.perform(action) == .done)
        #expect(await rig.mac.perform(.openURL("file:///Applications")) == .failed(.invalidURL))
        #expect(rig.workspace.opened.map(\.absoluteString) == ["things:///add"])
    }

    @Test func rememberedSchemeStopsAskingButNeverUnlocksForbiddenOnes() async {
        let rig = Rig()
        var asked = 0
        rig.mac.confirmURL = { _ in asked += 1; return asked == 1 ? .once : .always }
        for _ in 0..<4 { #expect(await rig.mac.perform(.openURL("Things:///add")) == .done) }
        #expect(asked == 2 && rig.mac.allowedSchemes == ["things"])
        #expect(await rig.mac.perform(.openURL("zoommtg://join")) == .done)
        #expect(asked == 3)
        rig.mac.allowedSchemes.insert("file")
        #expect(await rig.mac.perform(.openURL("file:///Applications")) == .failed(.invalidURL))
    }

    @Test func copiesTextButNeverClearsTheClipboard() async {
        let rig = Rig()
        #expect(await rig.mac.perform(.copyText("olá")) == .done)
        #expect(await rig.mac.perform(.copyText("")) == .failed(.unknown))
        #expect(rig.workspace.copied == ["olá"])
    }

    @Test func keepAwakeIsReleasedOnStop() async {
        let rig = Rig()
        rig.mac.start()
        #expect(await rig.mac.perform(.toggleKeepAwake) == .done)
        #expect(rig.power.isHeld && rig.mac.state.keepsAwake)
        rig.mac.stop()
        #expect(!rig.power.isHeld && !rig.mac.state.keepsAwake)
        rig.power.succeeds = false
        #expect(await rig.mac.perform(.toggleKeepAwake) == .failed(.unknown))
        #expect(!rig.mac.state.keepsAwake)
    }

    @Test func sequenceStopsAtFirstFailure() async {
        let rig = Rig()
        let steps = [DeckAction.copyText("1"), .openURL("javascript:1"), .copyText("2")].map { ActionStep(action: $0, delayAfter: .nan) }
        #expect(await rig.mac.perform(.sequence(steps)) == .failed(.invalidURL))
        #expect(rig.workspace.copied == ["1"])
        let huge = DeckAction.sequence((0..<8).map { _ in ActionStep(action: .sequence((0..<8).map { _ in ActionStep(action: .copyText("x")) })) })
        #expect(await rig.mac.perform(huge) == .failed(.unknown))
        #expect(rig.workspace.copied == ["1"])
    }

    @Test func stopInterruptsASequence() async {
        let rig = Rig()
        rig.mac.start()
        let steps = [ActionStep(action: .copyText("1"), delayAfter: 0.3), ActionStep(action: .toggleKeepAwake)]
        async let outcome = rig.mac.perform(.sequence(steps))
        #expect(await eventually { rig.workspace.copied == ["1"] })
        rig.mac.stop()
        #expect(await outcome == .failed(.cancelled))
        #expect(!rig.power.isHeld)
    }

    /// Esquecer um iPad cancela o que ele mandou fazer.
    @Test func cancellingTheTaskInterruptsASequence() async {
        let rig = Rig()
        let task = Task { await rig.mac.perform(.sequence([ActionStep(action: .copyText("1"), delayAfter: 30), ActionStep(action: .copyText("2"))])) }
        #expect(await eventually { rig.workspace.copied == ["1"] })
        task.cancel()
        #expect(await task.value == .failed(.cancelled))
        #expect(rig.workspace.copied == ["1"])
    }

    @Test func nothingIsReadWhileNobodyIsLooking() async throws {
        let scripts = FakeScripts { $0.object == .property("pPos", of: .application) ? .number(10) : .none }
        let rig = Rig(scripts: scripts, interval: .milliseconds(10))
        rig.workspace.running = [Player.music.rawValue]
        rig.mac.isSampling = false
        rig.mac.start()
        let track = NowPlaying(title: "Faixa", artist: "", duration: 200, position: 1, isPlaying: true, playerBundleID: Player.music.rawValue)
        rig.workspace.handler?(.player(PlayerNotice(player: .music, track: track)))
        try await Task.sleep(for: .milliseconds(150))
        let before = scripts.sent.count
        #expect(rig.mac.state.nowPlaying == track && rig.mac.state.stats == nil)
        rig.mac.isSampling = true
        #expect(await eventually { rig.mac.state.stats != nil && (rig.mac.state.nowPlaying?.position ?? 0) >= 10 })
        #expect(scripts.sent.count > before)
        rig.mac.isSampling = false
        #expect(rig.mac.state.stats == nil)
        try await Task.sleep(for: .milliseconds(50))
        let paused = scripts.sent.count
        try await Task.sleep(for: .milliseconds(150))
        #expect(scripts.sent.count == paused)
        rig.mac.stop()
    }

    @Test func statsAndFrontApp() async {
        let rig = Rig(interval: .milliseconds(20))
        rig.workspace.frontApp = MacApp(bundleID: "a.b", name: "A")
        rig.mac.start()
        #expect(rig.mac.state.frontAppBundleID == "a.b")
        rig.workspace.handler?(.frontApp(MacApp(bundleID: "c.d", name: "C")))
        #expect(rig.mac.state.frontAppName == "C")
        #expect(await eventually { rig.mac.state.stats?.cpu == 0.25 })
        rig.mac.stop()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(rig.mac.state == MacState())
    }
}

@MainActor @Suite struct ShortcutTests {
    @Test func runsInBackgroundWithArgumentsAsData() async {
        let rig = Rig(), name = "\"; do shell script \"x"
        #expect(await rig.mac.perform(.runShortcut(name: name, input: "in")) == .done)
        #expect(rig.workspace.openedInBackground.count == 1)
        #expect(rig.scripts.sent == [ScriptEvent(target: MacController.shortcutsHelper, code: "srctrun ", object: .named(name, type: "srct"), input: "in")])
        #expect(rig.workspace.opened.isEmpty)
    }

    @Test(arguments: [(errAENoSuchObject, ActionFailure.shortcutNotFound), (errAETimeout, .timedOut), (-609, .unknown)])
    func failuresNeverRunTwice(_ status: Int, _ failure: ActionFailure) async {
        let rig = Rig(scripts: FakeScripts { _ in throw ScriptError(status: status) })
        #expect(await rig.mac.perform(.runShortcut(name: "A", input: nil)) == .failed(failure))
        #expect(rig.workspace.opened.isEmpty)
    }

    @Test func deniedAutomationHandsOverToShortcutsApp() async {
        let rig = Rig(scripts: FakeScripts(status: .denied) { _ in throw ScriptError(status: errAEEventNotPermitted) })
        #expect(await rig.mac.perform(.runShortcut(name: "A b", input: nil)) == .running)
        #expect(rig.workspace.opened.map(\.absoluteString) == ["shortcuts://run-shortcut?name=A%20b"])
        rig.workspace.openSucceeds = false
        rig.workspace.running = [MacController.shortcutsHelper]
        #expect(await rig.mac.perform(.runShortcut(name: "A b", input: nil)) == .needsPermission(.automationShortcuts))
    }

    @Test func slowShortcutReportsRunningThenResult() async {
        let rig = Rig(scripts: FakeScripts { _ in try await Task.sleep(for: .seconds(1.5)); return .none })
        var reports = 0
        #expect(await rig.mac.perform(.runShortcut(name: "A", input: nil), onRunning: { reports += 1 }) == .done)
        #expect(reports == 1)
        #expect(await rig.mac.perform(.copyText("a"), onRunning: { reports += 1 }) == .done)
        try? await Task.sleep(for: .seconds(1.2))
        #expect(reports == 1)
    }

    @Test func listsNamesOnlyWithPermissionAndNeverPrompts() async {
        let granted = Rig(scripts: FakeScripts { _ in .texts(["b", "A", "b"]) })
        #expect(await granted.mac.shortcutNames() == ["A", "b"])
        let fresh = Rig(scripts: FakeScripts(status: .notAsked))
        #expect(await fresh.mac.shortcutNames() == [])
        #expect(fresh.scripts.sent.isEmpty && fresh.scripts.prompts.isEmpty)
        #expect(await fresh.mac.requestPermission(.automationShortcuts) == .notAsked)
        #expect(fresh.scripts.prompts == [MacController.shortcutsHelper])
    }
}

@MainActor @Suite struct PlayerTests {
    static let musicInfo: [AnyHashable: Any] = ["Player State": "Playing", "Name": "Faixa", "Artist": "Artista", "Total Time": 180_000]

    @Test func parsesNoticesAsUntrustedData() throws {
        let music = try #require(PlayerNotice(player: .music, info: Self.musicInfo)?.track)
        #expect(music == NowPlaying(title: "Faixa", artist: "Artista", duration: 180, isPlaying: true, playerBundleID: "com.apple.Music"))
        let spotify = try #require(PlayerNotice(player: .spotify, info: ["Player State": "Paused", "Name": String(repeating: "x", count: 5000), "Duration": 1000, "Playback Position": Double.nan])?.track)
        #expect(spotify.title.count == 300 && spotify.artist.isEmpty && spotify.duration == 1 && spotify.position == nil && !spotify.isPlaying)
        #expect(PlayerNotice(player: .music, info: ["Player State": "Stopped"]) == PlayerNotice(player: .music, track: nil))
        #expect(PlayerNotice(player: .music, info: ["Name": 3]) == nil)
        #expect(PlayerNotice(player: .music, info: nil) == nil)
    }

    @Test func playingPlayerWinsAndQuittingClears() throws {
        let rig = Rig(scripts: FakeScripts(status: .notAsked))
        rig.mac.start()
        func post(_ player: Player, _ state: String) {
            var info = Self.musicInfo
            info["Player State"] = state
            rig.workspace.handler?(.player(PlayerNotice(player: player, info: info)!))
        }
        post(.music, "Playing")
        #expect(rig.mac.state.nowPlaying == nil, "aviso de um leitor que não está aberto")
        rig.workspace.running = [Player.music.rawValue, Player.spotify.rawValue]
        post(.spotify, "Playing")
        post(.music, "Paused")
        #expect(rig.mac.state.nowPlaying?.playerBundleID == Player.spotify.rawValue)
        post(.music, "Playing")
        #expect(rig.mac.state.nowPlaying?.playerBundleID == Player.music.rawValue)
        rig.workspace.handler?(.terminated(bundleID: Player.music.rawValue))
        #expect(rig.mac.state.nowPlaying == nil)
        #expect(rig.scripts.sent.isEmpty && rig.scripts.prompts.isEmpty)
        rig.mac.stop()
    }

    @Test func readsCurrentTrackAndAdvancesPosition() async {
        let scripts = FakeScripts { event in
            switch event.object {
            case .property("pPlS", _): .code("kPSP")
            case .property("pnam", _): .text("Faixa")
            case .property("pArt", _): .text("Artista")
            case .property("pDur", _): .number(200_000)
            case .property("pPos", _): .number(10)
            default: .none
            }
        }
        let rig = Rig(scripts: scripts, interval: .milliseconds(20))
        rig.workspace.running = [Player.spotify.rawValue]
        rig.mac.start()
        #expect(await eventually { (rig.mac.state.nowPlaying?.position ?? 0) > 10 })
        #expect(rig.mac.state.nowPlaying?.duration == 200)
        #expect(rig.mac.state.nowPlaying?.isPlaying == true)
        rig.mac.stop()
    }

    @Test func mediaTargetsTheKnownPlayer() async {
        let rig = Rig(scripts: FakeScripts(status: .notAsked))
        #expect(await rig.mac.perform(.media(.next)) == .failed(.noPlayer))
        rig.workspace.running = [Player.music.rawValue, Player.spotify.rawValue]
        rig.mac.start()
        rig.workspace.handler?(.player(PlayerNotice(player: .spotify, info: Self.musicInfo)!))
        #expect(await rig.mac.perform(.media(.previous)) == .done)
        #expect(rig.scripts.sent == [ScriptEvent(target: "com.spotify.client", code: "spfyPrev")])
        rig.mac.stop()

        let denied = Rig(scripts: FakeScripts { _ in throw ScriptError(status: errAEEventNotPermitted) })
        denied.workspace.running = [Player.music.rawValue]
        #expect(await denied.mac.perform(.media(.playPause)) == .needsPermission(.automationMusic))
        #expect(denied.scripts.sent.first?.code == "hookPlPs")
    }
}

/// Usa o sistema verdadeiro, mas só para ler; os Apple Events vão para o próprio processo.
@MainActor @Suite(.serialized) struct SystemTests {
    @Test func statsDeltasSurviveCounterWrap() {
        let now = ContinuousClock.now
        let old = StatsReading(time: now, busyTicks: .max - 9, idleTicks: 0, memoryUsed: 1, memoryTotal: 2, bytesIn: ["en0": .max - 99], bytesOut: [:])
        let new = StatsReading(time: now + .seconds(2), busyTicks: 20, idleTicks: 70, memoryUsed: 1, memoryTotal: 2, bytesIn: ["en0": 100, "en5": 9_000], bytesOut: ["en0": 5])
        let stats = new.stats(since: old)
        #expect(stats.cpu == 0.3)
        #expect(stats.bytesInPerSecond == 100)
        #expect(stats.bytesOutPerSecond == 0)
        #expect(new.stats(since: new).cpu == 0)
    }

    @Test func readsThisMac() throws {
        let reading = try #require(SystemStatsReader().read())
        #expect(reading.memoryUsed > 0 && reading.memoryUsed < reading.memoryTotal)
        #expect(reading.busyTicks > 0 && reading.idleTicks > 0)
        if let level = reading.batteryLevel { #expect((0...1).contains(level)) }
        let audio = CoreAudioHardware()
        if let device = audio.defaultDevice(.output), let volume = audio.volume(device, .output) { #expect((0...1).contains(volume)) }
        audio.observe {}
        audio.stopObserving()
    }

    @Test func listsAppsAndDrawsIcons() async throws {
        let apps = await AppCatalog.apps(in: AppCatalog.folders, extra: AppCatalog.otherApps())
        #expect(Set(apps.map(\.bundleID)).count == apps.count)
        #expect(apps.contains { $0.bundleID == "com.apple.finder" } && apps.contains { $0.bundleID == "com.apple.Safari" })
        #expect(!apps.contains { $0.name.hasSuffix(".app") })
        let png = try #require(MacController().icon(bundleID: "com.apple.finder", size: 64))
        #expect(await MacController().renderIcon(bundleID: "com.apple.finder", size: 64) == png)
        let image = try #require(NSBitmapImageRep(data: png))
        #expect(image.pixelsWide == 64 && image.pixelsHigh == 64)
        #expect(image.colorAt(x: 32, y: 32)?.alphaComponent == 1)
        #expect(MacController().icon(bundleID: "com.example.missing", size: 64) == nil)
    }

    @Test func appleEventsCarryDataAndMapErrors() async throws {
        let receiver = EventReceiver()
        let manager = NSAppleEventManager.shared()
        manager.setEventHandler(receiver, andSelector: #selector(EventReceiver.handle(_:reply:)), forEventClass: "srct".fourCharCode, andEventID: "run ".fourCharCode)
        defer { manager.removeEventHandler(forEventClass: "srct".fourCharCode, andEventID: "run ".fourCharCode) }
        for (name, expected) in [("olá \"x\"", ScriptReply.text("olá \"x\"|entrada")), ("falha", nil)] {
            let event = ScriptEvent(target: "", code: "srctrun ", object: .named(name, type: "srct"), input: "entrada")
            let reply = try event.descriptor(address: .currentProcess()).sendEvent(options: .waitForReply, timeout: 5)
            if let expected {
                #expect(ScriptReply(reply.paramDescriptor(forKeyword: keyDirectObject)) == expected)
            } else {
                #expect(reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value == Int32(errAENoSuchObject))
            }
        }
    }

    @Test func objectSpecifiersHaveTheStandardShape() {
        let names = ScriptObject.property("pnam", of: .every("srct")).descriptor
        #expect(names.descriptorType == "obj ".fourCharCode)
        #expect(names.forKeyword("seld".fourCharCode)?.typeCodeValue == "pnam".fourCharCode)
        let all = names.forKeyword("from".fourCharCode)
        #expect(all?.descriptorType == "obj ".fourCharCode)
        #expect(all?.forKeyword("form".fourCharCode)?.enumCodeValue == "indx".fourCharCode)
        #expect(all?.forKeyword("seld".fourCharCode)?.descriptorType == "abso".fourCharCode)
        #expect(all?.forKeyword("seld".fourCharCode)?.data == withUnsafeBytes(of: "all ".fourCharCode) { Data($0) })
        #expect(all?.forKeyword("from".fourCharCode)?.descriptorType == typeNull)
    }

    @Test func senderReportsAppThatIsNotRunning() async {
        let sender = SystemScriptSender()
        await #expect(throws: ScriptError(status: procNotFound)) {
            try await sender.send(.get(.application, from: "pt.cooptec.painel.inexistente"), timeout: 2)
        }
        #expect(await sender.permission(for: "pt.cooptec.painel.inexistente", ask: false) == .appNotRunning)
    }
}

private final class EventReceiver: NSObject {
    @objc func handle(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        let name = event.paramDescriptor(forKeyword: keyDirectObject)?.forKeyword("seld".fourCharCode)?.stringValue ?? ""
        if name == "falha" {
            reply.setParam(.init(int32: Int32(errAENoSuchObject)), forKeyword: keyErrorNumber)
        } else {
            reply.setParam(.init(string: name + "|" + (event.paramDescriptor(forKeyword: "inpt".fourCharCode)?.stringValue ?? "")), forKeyword: keyDirectObject)
        }
    }
}
#endif
