import Effect
import Testing

/// A `for` loop's `var` bindings used across `#yield`, compared with the same loop in plain Swift.
@Suite("End to end: loop bindings")
struct EndToEndLoopBindingTests {
    @Test("A for case pattern's var binding is mutable across #yield")
    func forCaseVariable() async throws {
        let effect: Effect<Int, Never, NoRequirements> = #effect {
            var sum = 0
            for case .some(var item) in [1, nil, 2] {
                item += #yield(Effect.succeed(10))
                sum += item
            }
            return sum
        }
        var sum = 0
        for case .some(var item) in [1, nil, 2] {
            item += 10
            sum += item
        }
        #expect(try await Effect.run(effect) == sum)
    }

    @Test("A for loop's var binding is mutable across a #yield in its where clause")
    func forWhereVariable() async throws {
        let effect: Effect<Int, Never, NoRequirements> = #effect {
            var sum = 0
            for var x in 1...2 where #yield(Effect.succeed(true)) {
                x += 10
                sum += x
            }
            return sum
        }
        var sum = 0
        for var x in 1...2 where true {
            x += 10
            sum += x
        }
        #expect(try await Effect.run(effect) == sum)
    }
}
