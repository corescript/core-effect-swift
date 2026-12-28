import CoreEffect
import Testing

/// CS-0001 verification gate 2: long chains and loops run, and are released, in constant
/// call-stack depth; plus Effect 4.1.7 `Effect.test.ts`, `describe("stack safety")`.
@Suite("Stack safety")
struct StackSafetyTests {
    @Test("1,000,000 chained flatMaps")
    func millionFlatMaps() async throws {
        var chain = Effect.succeed(0)
        for _ in 0..<1_000_000 {
            chain = chain.flatMap { .succeed(($0 as! Int) + 1) }
        }
        #expect(try await value(chain, as: Int.self) == 1_000_000)
        #expect(try Effect.runSync(chain) as? Int == 1_000_000)
    }

    @Test("a 1,000,000-iteration generator loop")
    func millionIterationGenerator() async throws {
        let loop = Effect.gen { CountingLoop(iterations: 1_000_000) }
        #expect(try await value(loop, as: Int.self) == 1_000_000)
        #expect(try Effect.runSync(loop) as? Int == 1_000_000)
    }

    @Test("deeply nested generators complete, with and without an asynchronous innermost step")
    func nestedGenerators() async throws {
        #expect(try Effect.runSync(Self.nest(100_000, .succeed(0))) as? Int == 100_000)
        #expect(try await value(Self.nest(100_000, Effect.yieldNow.as(1)), as: Int.self) == 100_001)
        #expect(
            Effect.runSyncExit(Self.nest(100_000, .fail("innermost"))).shape
                == #"Failure(Fail("innermost"))"#
        )
    }

    @Test("lazily nested map continuations")
    func lazilyNestedMaps() throws {
        @Sendable func loop(_ n: Int) -> Effect {
            n == 0 ? .succeed(0) : Effect.suspend { loop(n - 1) }.map { ($0 as! Int) + 1 }
        }
        #expect(try Effect.runSync(loop(100_000)) as? Int == 100_000)
    }

    @Test("recursion")
    func recursion() async throws {
        @Sendable func loop(_ n: Int) -> Effect {
            n == 0 ? .void : Effect.void.flatMap { _ in loop(n - 1) }
        }
        _ = try await run(loop(1_000_000))
    }

    /// `nest(n, innermost) = gen(function* () { return (yield* nest(n - 1, innermost)) + 1 })`.
    private static func nest(_ depth: Int, _ innermost: Effect) -> Effect {
        depth == 0 ? innermost : .gen { Nested(.suspend { nest(depth - 1, innermost) }) }
    }
}

/// `function* () { let count = 0; for (let i = 0; i < n; i++) count = yield* succeed(count + 1);
/// return count }`.
private final class CountingLoop: Generator {
    private let iterations: Int
    private var index = 0

    init(iterations: Int) {
        self.iterations = iterations
    }

    func next(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        let count = value as? Int ?? 0
        guard index < iterations else { return .returned(count) }
        index += 1
        return .yielded(.succeed(count + 1))
    }

    func `throw`(_ error: Any) throws -> GeneratorResult<Effect, Any> {
        throw TestError("\(error)")
    }

    func `return`(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        .returned(value)
    }
}

/// `function* () { return (yield* inner) + 1 }`.
private final class Nested: Generator {
    private let inner: Effect
    private var started = false

    init(_ inner: Effect) {
        self.inner = inner
    }

    func next(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        guard started else {
            started = true
            return .yielded(inner)
        }
        return .returned(try Box(value).unbox(as: Int.self) + 1)
    }

    func `throw`(_ error: Any) throws -> GeneratorResult<Effect, Any> {
        throw TestError("\(error)")
    }

    func `return`(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        .returned(value)
    }
}
