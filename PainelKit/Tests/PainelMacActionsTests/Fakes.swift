#if os(macOS)
import CoreAudio
import Foundation
import PainelModel
import os
@testable import PainelMacActions

@MainActor final class FakeWorkspace: Workspace {
    var frontApp: MacApp?
    var running: Set<String> = []
    var installed: Set<String> = [MacController.shortcutsHelper]
    var opened: [URL] = []
    var openedInBackground: [URL] = []
    var copied: [String] = []
    var openSucceeds = true
    private(set) var handler: ((WorkspaceEvent) -> Void)?

    func isRunning(_ bundleID: String) -> Bool { running.contains(bundleID) }
    func appURL(_ bundleID: String) -> URL? { installed.contains(bundleID) ? URL(filePath: "/fake/\(bundleID).app") : nil }
    func openApp(at url: URL, inBackground: Bool) async -> Bool {
        if inBackground { openedInBackground.append(url) } else { opened.append(url) }
        return openSucceeds
    }
    func open(_ url: URL) async -> Bool { opened.append(url); return openSucceeds }
    func copy(_ text: String) -> Bool { copied.append(text); return true }
    func observe(_ handler: @escaping @MainActor (WorkspaceEvent) -> Void) { self.handler = handler }
    func stopObserving() { handler = nil }
}

@MainActor final class FakeAudio: AudioHardware {
    struct Device { var volume: Double?; var muted: Bool?; var isFixed = false }
    var devices: [AudioScope: Device]
    private(set) var onChange: (() -> Void)?
    init(output: Device? = Device(volume: 0.5, muted: false), input: Device? = Device(volume: 0.8, muted: false)) {
        devices = [:]
        devices[.output] = output
        devices[.input] = input
    }
    func defaultDevice(_ scope: AudioScope) -> AudioObjectID? { devices[scope] == nil ? nil : scope == .output ? 1 : 2 }
    func volume(_ device: AudioObjectID, _ scope: AudioScope) -> Double? { devices[scope]?.volume }
    func setVolume(_ value: Double, _ device: AudioObjectID, _ scope: AudioScope) -> Bool {
        guard devices[scope]?.volume != nil, devices[scope]?.isFixed == false else { return false }
        devices[scope]?.volume = value
        return true
    }
    func isMuted(_ device: AudioObjectID, _ scope: AudioScope) -> Bool? { devices[scope]?.muted }
    func setMuted(_ value: Bool, _ device: AudioObjectID, _ scope: AudioScope) -> Bool {
        guard devices[scope]?.muted != nil, devices[scope]?.isFixed == false else { return false }
        devices[scope]?.muted = value
        return true
    }
    func observe(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stopObserving() { onChange = nil }
}

final class FakeScripts: ScriptSending {
    typealias Reply = @Sendable (ScriptEvent) async throws -> ScriptReply
    private let log = OSAllocatedUnfairLock<[ScriptEvent]>(initialState: [])
    private let asked = OSAllocatedUnfairLock<[String]>(initialState: [])
    let status: PermissionStatus
    let reply: Reply
    init(status: PermissionStatus = .granted, reply: @escaping Reply = { _ in .none }) { self.status = status; self.reply = reply }
    var sent: [ScriptEvent] { log.withLock { $0 } }
    /// Alvos para os quais se mostrou o pedido do sistema.
    var prompts: [String] { asked.withLock { $0 } }
    func send(_ event: ScriptEvent, timeout: TimeInterval) async throws -> ScriptReply {
        log.withLock { $0.append(event) }
        return try await reply(event)
    }
    func permission(for target: String, ask: Bool) async -> PermissionStatus {
        if ask { asked.withLock { $0.append(target) } }
        return status
    }
}

@MainActor final class FakePower: PowerAssertion {
    var isHeld = false
    var succeeds = true
    func hold() -> Bool { isHeld = succeeds; return succeeds }
    func release() { isHeld = false }
}

final class FakeStats: StatsReader {
    private let count = OSAllocatedUnfairLock<UInt32>(initialState: 0)
    func read() -> StatsReading? {
        let n = count.withLock { $0 += 1; return $0 }
        return StatsReading(time: .now, busyTicks: n * 25, idleTicks: n * 75, memoryUsed: 4, memoryTotal: 8, bytesIn: [:], bytesOut: [:])
    }
}

@MainActor struct Rig {
    let workspace = FakeWorkspace(), audio: FakeAudio, scripts: FakeScripts, power = FakePower(), mac: MacController
    init(audio: FakeAudio = FakeAudio(), scripts: FakeScripts = FakeScripts(), interval: Duration = .seconds(60)) {
        self.audio = audio
        self.scripts = scripts
        mac = MacController(workspace: workspace, audio: audio, scripts: scripts, power: power, stats: FakeStats(), interval: interval)
    }
}

/// Espera até a condição ser verdadeira, no máximo 5 s.
@MainActor func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<500 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
#endif
