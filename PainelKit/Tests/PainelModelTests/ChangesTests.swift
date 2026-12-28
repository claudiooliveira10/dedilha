import Observation
import PainelModel
import Testing

@MainActor @Observable private final class Counter { var value = 0 }

@MainActor @Test(.timeLimit(.minutes(1))) func changesStartsWithTheCurrentValueAndFollowsEachOne() async {
    let counter = Counter()
    var seen: [Int] = []
    for await value in changes(of: { counter.value }) {
        seen.append(value)
        if value == 3 { break }
        counter.value += 1
    }
    #expect(seen == [0, 1, 2, 3])
}
