import Foundation
import Testing
@testable import PainelModel

@Test func actionRoundTrips() throws {
    let a = DeckAction.sequence([ActionStep(action: .openApp(bundleID: "com.apple.Music", name: "Music"), delayAfter: 0.5), ActionStep(action: .volume(.set(0.3)))])
    #expect(try JSONDecoder().decode(DeckAction.self, from: JSONEncoder().encode(a)) == a)
}

@Test func framesTouchingDoNotIntersect() {
    #expect(!GridFrame(column: 0, row: 0, width: 2).intersects(GridFrame(column: 2, row: 0)))
    #expect(GridFrame(column: 0, row: 0, width: 2, height: 2).intersects(GridFrame(column: 1, row: 1)))
}
