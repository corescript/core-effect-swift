import Effect
import Testing

// The worked example of `guides/getting-started.md`, verbatim; its top-level statements run in
// the test.

enum FetchError: Error, Equatable {
    case notFound(item: Int)
}

@EffectFn
func fetchPrice(of item: Int) -> Effect<Int, FetchError, NoRequirements> {
    guard item != 0 else {
        throw FetchError.notFound(item: item)
    }
    #yield(Effect.sleep(for: .milliseconds(10)))
    return item * 100
}

@EffectFn
func total(of items: [Int]) -> Effect<Int, FetchError, NoRequirements> {
    let prices = #yield(Effect.forEach(items, concurrency: .bounded(4)) { fetchPrice(of: $0) })
    return prices.reduce(0, +)
}

@Test func gettingStartedWorkedExample() async throws {
    let sum = try await Effect.run(total(of: [1, 2, 3]).retry(times: 2))  // 600
    #expect(sum == 600)

    var reported: Int?
    do {
        _ = try await Effect.run(total(of: [1, 0]))
    } catch FetchError.notFound(let item) {
        print("No price for item \(item)")  // No price for item 0
        reported = item
    }
    #expect(reported == 0)
}
