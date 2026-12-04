import CoreEffect
import Synchronization
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Random.test.ts`.
@Suite("Random")
struct RandomTests {
    @Test("next - generates a number between 0 inclusive and 1 exclusive")
    func nextInUnitInterval() async throws {
        let value = try await value(.randomDouble, as: Double.self)
        #expect(value >= 0 && value < 1)
    }

    @Test("nextBoolean - is deterministic with the same seed")
    func nextBoolDeterministic() async throws {
        let program = Effect.all([.randomBool, .randomBool, .randomBool])
        let first = try await value(program.withRandomSeed("next-boolean-seed"), as: [Any].self)
        let second = try await value(program.withRandomSeed("next-boolean-seed"), as: [Any].self)
        #expect(first.map { $0 as! Bool } == second.map { $0 as! Bool })
    }

    @Test("nextBoolean - uses a strict greater-than threshold")
    func nextBoolThreshold() async throws {
        let program = Effect.all([.randomBool, .randomBool, .randomBool])
            .locally(References.random, FixedRandom([0.5, 0.500001, 0.1]) as any Random)
        let values = try await value(program, as: [Any].self).map { $0 as! Bool }
        #expect(values == [false, true, false])
    }

    @Test("nextInt - generates a safe integer")
    func nextIntIsSafe() async throws {
        let value = try await value(.randomInt, as: Int.self)
        #expect(abs(value) <= 9_007_199_254_740_991)
    }

    struct Bounds: Sendable {
        let lower: Double
        let upper: Double
        let draw: Double
        let expected: Double

        static let cases = [
            Bounds(lower: 10, upper: 20, draw: 1 - .ulpOfOne, expected: 20 - 0x1p-48),
            Bounds(lower: 1e16, upper: 1e16 + 2, draw: 0.75, expected: 1e16),
            Bounds(lower: -1e16 - 2, upper: -1e16, draw: 0.75, expected: -1e16 - 2),
            Bounds(
                lower: -.leastNonzeroMagnitude,
                upper: 0,
                draw: 0.75,
                expected: -.leastNonzeroMagnitude
            ),
        ]
    }

    @Test("nextBetween - excludes a rounded upper bound", arguments: Bounds.cases)
    func nextBetweenExcludesUpperBound(_ bounds: Bounds) async throws {
        let program = Effect.random(in: bounds.lower..<bounds.upper)
            .locally(References.random, FixedRandom([bounds.draw]) as any Random)
        let value = try await value(program, as: Double.self)
        #expect(value >= bounds.lower && value < bounds.upper)
        #expect(value == bounds.expected)
    }

    @Test("nextBetween - preserves degenerate bounds")
    func nextBetweenDegenerate() async throws {
        let program = Effect.random(in: 10..<10)
            .locally(References.random, FixedRandom([0.75]) as any Random)
        #expect(try await value(program, as: Double.self) == 10)
    }

    @Test("nextBetween - generates number in half-open range")
    func nextBetweenRange() async throws {
        for _ in 0..<100 {
            let value = try await value(.random(in: 10..<20), as: Double.self)
            #expect(value >= 10 && value < 20)
        }
    }

    @Test("nextBetween - does not round the bounds")
    func nextBetweenKeepsBounds() async throws {
        let program = Effect.random(in: 10.5..<20.5)
            .locally(References.random, FixedRandom([0]) as any Random)
        #expect(try await value(program, as: Double.self) == 10.5)
    }

    @Test("nextBetween - handles negative ranges")
    func nextBetweenNegative() async throws {
        for _ in 0..<100 {
            let value = try await value(.random(in: -20..<(-10)), as: Double.self)
            #expect(value >= -20 && value < -10)
        }
    }

    @Test("nextIntBetween - generates integer in closed range")
    func nextIntClosed() async throws {
        for _ in 0..<100 {
            let value = try await value(.randomInt(in: 1...6), as: Int.self)
            #expect((1...6).contains(value))
        }
        let top = Effect.randomInt(in: 1...6)
            .locally(References.random, FixedRandom([0.99999]) as any Random)
        #expect(try await value(top, as: Int.self) == 6)
    }

    @Test("nextIntBetween - excludes the upper bound in half-open ranges")
    func nextIntHalfOpen() async throws {
        let top = Effect.randomInt(in: 1..<6)
            .locally(References.random, FixedRandom([0.99999]) as any Random)
        #expect(try await value(top, as: Int.self) == 5)
    }

    @Test("shuffle - returns a shuffled copy of all values")
    func shuffleKeepsValues() async throws {
        let output = try await value(.shuffled([1, 2, 3, 4, 5]), as: [Any].self)
        #expect(output.map { $0 as! Int }.sorted() == [1, 2, 3, 4, 5])
    }

    @Test("shuffle - is deterministic with the same seed")
    func shuffleDeterministic() async throws {
        let program = Effect.shuffled([1, 2, 3, 4, 5]).withRandomSeed("shuffle-seed")
        let first = try await value(program, as: [Any].self).map { $0 as! Int }
        let second = try await value(program, as: [Any].self).map { $0 as! Int }
        #expect(first == second)
    }

    @Test("withSeed - restarts the sequence on each evaluation of a reused effect")
    func withSeedRestarts() async throws {
        let seeded = Effect.all([.randomDouble, .randomDouble]).withRandomSeed("my-seed")
        let first = try await value(seeded, as: [Any].self).map { $0 as! Double }
        let second = try await value(seeded, as: [Any].self).map { $0 as! Double }
        #expect(first[0] != first[1])
        #expect(first == second)
    }

    @Test("withSeed - distinguishes one-character and partial-word string seeds")
    func withSeedDistinguishesStrings() async throws {
        let draws: @Sendable (String) async throws -> [Double] = { seed in
            let program = Effect.all(Array(repeating: Effect.randomDouble, count: 5))
            return try await value(program.withRandomSeed(seed), as: [Any].self)
                .map { $0 as! Double }
        }
        let seeds = ["", "a", "b", "1234a", "1234b", "1234ab", "1234ac", "😀", "😁", "🐀"]
        var sequences: [[Double]] = []
        for seed in seeds { sequences.append(try await draws(seed)) }
        #expect(Set(sequences.map { $0.description }).count == seeds.count)
    }

    @Test("withSeed - draws the same numbers as upstream Effect for a seed")
    func withSeedMatchesUpstream() async throws {
        let program = Effect.all([
            .randomDouble, .randomDouble, .randomInt, .randomBool, .shuffled([1, 2, 3, 4, 5]),
        ])
        let numeric = try await value(program.withRandomSeed(12345), as: [Any].self)
        #expect(numeric[0] as? Double == 0.6248864015179046)
        #expect(numeric[1] as? Double == 0.5936462257624373)
        #expect(numeric[2] as? Int == 8_469_867_778_058_927)
        #expect(numeric[3] as? Bool == true)
        #expect((numeric[4] as? [Any])?.map { $0 as! Int } == [5, 3, 2, 4, 1])
        let text = try await value(program.withRandomSeed("my-seed"), as: [Any].self)
        #expect(text[0] as? Double == 0.018368576514773527)
        #expect(text[2] as? Int == -290_862_704_431_721)
        let astral = try await value(program.withRandomSeed("😀"), as: [Any].self)
        #expect(astral[0] as? Double == 0.6604145151508894)
        #expect((astral[4] as? [Any])?.map { $0 as! Int } == [2, 5, 4, 1, 3])
        let long = SeededRandom(seed: 7)
        let values = (0..<600).map { _ in long.nextDouble() }
        #expect(values[0] == 0.9268939550231214)
        #expect(values[255] == 0.8873974131525392)
        #expect(values[256] == 0.22961779148347283)
        #expect(values[599] == 0.5711718677244729)
    }

    @Test("the random reference defaults to the system generator")
    func defaultRandom() async throws {
        #expect(try await value(.random, as: (any Random).self) is LiveRandom)
    }
}

/// A generator returning fixed doubles in order, then 0.
private final class FixedRandom: Random {
    private let values: [Double]
    private let index = Synchronization.Mutex(0)

    init(_ values: [Double]) {
        self.values = values
    }

    func nextInt() -> Int { 0 }

    func nextDouble() -> Double {
        index.withLock { index in
            defer { index += 1 }
            return index < values.count ? values[index] : 0
        }
    }
}
