import Effect
import Synchronization
import Testing

/// The typed side of Effect 4.1.7 `packages/effect/test/Random.test.ts`: the random effects
/// succeed with their Swift types, and typed generators are the ones effects draw from.
@Suite("Random")
struct RandomTests {
    @Test("withSeed - works with numeric seeds")
    func numericSeed() async throws {
        let (first, second, shuffled) = try await Effect.run(
            Effect.all(Effect.randomDouble, .randomDouble, .shuffled([1, 2, 3, 4, 5]))
                .withRandomSeed(12345)
        )
        #expect(first == 0.6248864015179046)
        #expect(second == 0.5936462257624373)
        #expect(shuffled.count == 5)
        let seeded = SeededRandom(seed: 12345)
        #expect([seeded.nextDouble(), seeded.nextDouble()] == [first, second])
    }

    @Test("withSeed - restarts the sequence on each evaluation of a reused effect")
    func seedRestartsPerRun() async throws {
        let draws = Effect.all(Effect.randomInt, .randomInt).withRandomSeed("seed")
        let first = try await Effect.run(draws)
        let second = try await Effect.run(draws)
        #expect(first == second)
    }

    @Test("nextIntBetween - generates integer in closed range")
    func intInClosedRange() async throws {
        let values = try await Effect.run(
            Effect.forEach(0..<50) { _ in Effect.randomInt(in: 1...3) }.withRandomSeed(7)
        )
        #expect(values.allSatisfy { (1...3).contains($0) })
        #expect(Set(values) == [1, 2, 3])
    }

    @Test("nextBetween - generates number in half-open range")
    func doubleInRange() async throws {
        let value = try await Effect.run(Effect.random(in: 2.0..<3.0))
        #expect((2.0..<3.0).contains(value))
    }

    @Test("shuffle - returns a shuffled copy of all values")
    func shuffleKeepsElementType() async throws {
        let shuffled: [String] = try await Effect.run(Effect.shuffled(["a", "b", "c", "d"]))
        #expect(shuffled.sorted() == ["a", "b", "c", "d"])
    }

    @Test("a typed generator provided as References.Random is the one effects draw from")
    func typedGeneratorIsTheFiberGenerator() async throws {
        let random = CountingRandom()
        let (int, double, bool, same) = try await Effect.run(
            Effect.all(
                Effect.randomInt,
                .randomDouble,
                .randomBool,
                Effect.random.map { $0 as? CountingRandom === random }
            )
            .providingReference(References.Random.self, random)
        )
        #expect(int == 1)
        #expect(double == 0.75)
        #expect(bool)
        #expect(same)
    }

    @Test("the random reference defaults to the system generator")
    func defaultRandom() async throws {
        #expect(References.Random.defaultValue is LiveRandom)
        #expect(try await Effect.run(Effect.random.map { $0 is LiveRandom }))
    }
}

/// A generator counting its integer draws and drawing 0.75 otherwise.
private final class CountingRandom: Random {
    private let count = Mutex(0)

    func nextInt() -> Int {
        count.withLock { count in
            count += 1
            return count
        }
    }

    func nextDouble() -> Double { 0.75 }
}
