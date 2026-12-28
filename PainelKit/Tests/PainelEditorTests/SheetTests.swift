#if os(macOS)
import AppKit
import PainelModel
import PainelStore
import SwiftUI
import Testing
@testable import PainelEditor

/// Folhas do editor com o teclado do Mac. As janelas ficam fora do ecrã e não tiram o foco a ninguém.
@MainActor @Suite(.serialized) struct SheetTests {
    @MainActor @Observable final class Presented { var isOn = true }
    private final class KeyWindow: NSWindow { override var isKeyWindow: Bool { true } }

    private func open(_ sheet: some View) async throws -> (window: NSWindow, presented: Presented) {
        let presented = Presented()
        let window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Color.clear.sheet(isPresented: Binding(get: { presented.isOn }, set: { presented.isOn = $0 })) { sheet })
        window.setFrameOrigin(NSPoint(x: -9_000, y: -9_000))
        window.orderBack(nil)
        for _ in 0..<30 where window.attachedSheet == nil { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(300))
        return (window, presented)
    }

    private func pressEscape(_ window: NSWindow) async throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                  characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        // Como a app faz: primeiro os atalhos, depois quem tem o foco.
        if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        try await Task.sleep(for: .milliseconds(300))
    }

    @Test(arguments: 0..<4) func escapeClosesTheSheet(index: Int) async throws {
        let store = DeckStore.demo(), catalog = MacCatalog(apps: [MacApp(bundleID: "a.b", name: "App")])
        let sheet: AnyView = switch index {
        case 0: AnyView(AddTileView(store: store, pageID: store.rootPages()[0].id, catalog: catalog))
        case 1: AnyView(IconPicker(catalog: catalog, icon: .constant(.symbol("star"))))
        case 2: AnyView(AppPicker(catalog: catalog) { _ in })
        default: AnyView(SequenceEditor(steps: .constant([]), store: store, catalog: catalog))
        }
        let (window, presented) = try await open(sheet)
        defer { window.close() }
        try await pressEscape(try #require(window.attachedSheet))
        #expect(!presented.isOn)
    }

    @Test func escapeClearsTheSearchFirst() async throws {
        let (window, presented) = try await open(AppPicker(catalog: MacCatalog(apps: [MacApp(bundleID: "a.b", name: "App")])) { _ in })
        defer { window.close() }
        let sheet = try #require(window.attachedSheet)
        func find(_ view: NSView) -> NSSearchField? { view as? NSSearchField ?? view.subviews.lazy.compactMap(find).first }
        let field = try #require(sheet.contentView?.superview.flatMap(find))
        sheet.makeFirstResponder(field)
        field.currentEditor()?.insertText("App")
        try await Task.sleep(for: .milliseconds(200))
        try await pressEscape(sheet)
        #expect(presented.isOn && field.stringValue.isEmpty)
        try await pressEscape(sheet)
        #expect(!presented.isOn)
    }
}
#endif
