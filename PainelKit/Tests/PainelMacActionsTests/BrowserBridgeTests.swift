import Foundation
import Network
import PainelModel
import Testing
@testable import PainelMacActions

@MainActor @Suite struct BrowserBridgeTests {
    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<300 { if condition() { return true }; try? await Task.sleep(for: .milliseconds(10)) }
        return condition()
    }

    private func client(_ port: NWEndpoint.Port, origin: String) -> URLSessionWebSocketTask {
        var request = URLRequest(url: URL(string: "ws://127.0.0.1:\(port)")!)
        request.timeoutInterval = 5
        request.setValue(origin, forHTTPHeaderField: "Origin")
        let task = URLSession(configuration: .ephemeral).webSocketTask(with: request)
        task.resume()
        return task
    }

    @Test func extensionSendsTracksAndReceivesCommands() async throws {
        let bridge = BrowserBridge(port: .any); defer { bridge.stop() }
        var tracks: [NowPlaying?] = []
        bridge.onTrack = { tracks.append($0) }
        bridge.start()
        #expect(await eventually { (bridge.actualPort?.rawValue ?? 0) != 0 })
        let socket = client(try #require(bridge.actualPort), origin: BrowserBridge.origin)
        #expect(!bridge.send(.next), "ainda nada a tocar")
        try await socket.send(.string(#"{"browser":"Google Chrome","track":{"title":"Maré","artist":"Banda","isPlaying":true,"duration":200,"position":3}}"#))
        #expect(await eventually { tracks == [NowPlaying(title: "Maré", artist: "Banda", duration: 200, position: 3, isPlaying: true, playerBundleID: "com.google.Chrome")] })
        #expect(bridge.send(.playPause))
        guard case .string("playPause") = try await socket.receive() else { Issue.record("comando errado"); return }
        socket.cancel(with: .goingAway, reason: nil)
        #expect(await eventually { tracks.count == 2 && tracks[1] == nil })
        #expect(!bridge.send(.next))
    }

    @Test(arguments: ["https://example.com", "chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "null"])
    func webPagesAndOtherExtensionsAreRefused(origin: String) async throws {
        let bridge = BrowserBridge(port: .any); defer { bridge.stop() }
        var count = 0
        bridge.onTrack = { _ in count += 1 }
        bridge.start()
        #expect(await eventually { (bridge.actualPort?.rawValue ?? 0) != 0 })
        let socket = client(try #require(bridge.actualPort), origin: origin)
        await #expect(throws: (any Error).self) {
            try await socket.send(.string(#"{"browser":"x","track":{"title":"a","artist":"","isPlaying":true}}"#))
            _ = try await socket.receive()
        }
        #expect(count == 0)
        #expect(bridge.connectionCount == 0, "o lugar tem de ficar livre")
    }
}
