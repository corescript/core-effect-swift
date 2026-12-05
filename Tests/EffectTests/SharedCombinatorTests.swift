import Effect
import Testing

/// A custom effect type, written as a dependent would with `import Effect` alone.
private struct Greeting: Effectful {
    let name: String

    var body: Effect<String, TestError, NoRequirements> {
        name.isEmpty ? .fail(TestError("no name")) : .succeed("Hello, \(name)")
    }
}

/// A custom scoped effect type: its body is scoped, so it is scoped.
private struct Resource: Effectful {
    let log: Log

    var body: ScopedEffect<Int, Never, NoRequirements> {
        Effect.acquireRelease(acquire: log.record("acquire").as(42)) { _, _ in
            log.record("release")
        }
    }
}

/// CS-0001's shared `Effectful` combinators on `Effect`, `ScopedEffect` and custom types: the
/// same surface, with every chain that involves a scoped effect staying scoped.
@Suite("Shared Effectful combinators")
struct SharedCombinatorTests {
    @Test("a custom Effectful type gets the combinator surface")
    func customEffectful() async throws {
        let shouted: Effect<String, TestError, NoRequirements> = Greeting(name: "Ada")
            .map { $0.uppercased() }
        #expect(try await Effect.run(shouted) == "HELLO, ADA")
        let recovered = Greeting(name: "").catch { _ in .succeed("anonymous") }
        #expect(try await Effect.run(recovered) == "anonymous")
        #expect(try await Effect.run(Greeting(name: "Bo")) == "Hello, Bo")
    }

    @Test("a custom scoped Effectful type stays scoped until a scope closes it")
    func customScopedEffectful() async throws {
        let log = Log()
        let doubled: ScopedEffect<Int, Never, NoRequirements> = Resource(log: log).map { $0 * 2 }
        let used = Effect.scoped(doubled.tap { value in log.record("use \(value)") })
        #expect(try await Effect.run(used) == 84)
        #expect(log.entries == ["acquire", "use 84", "release"])
    }

    @Test("chaining a scoped effect with an unscoped one stays scoped")
    func mixedChainsStayScoped() async throws {
        let log = Log()
        let scoped = Effect.acquireRelease(acquire: Effect.succeed(1)) { _, _ in
            log.record("release")
        }
        let afterUnscoped: ScopedEffect<Int, Never, NoRequirements> = Effect.succeed(1)
            .flatMap { _ in scoped }
        let thenUnscoped: ScopedEffect<Int, Never, NoRequirements> =
            scoped
            .flatMap { value in Effect.succeed(value + 1) }
        let zipped: ScopedEffect<(Int, Int), Never, NoRequirements> = scoped.zip(Effect.succeed(2))
        let sequenced: ScopedEffect<Int, Never, NoRequirements> = log.record("first")
            .andThen(scoped)
        #expect(try await Effect.run(Effect.scoped(afterUnscoped)) == 1)
        #expect(try await Effect.run(Effect.scoped(thenUnscoped)) == 2)
        #expect(try await Effect.run(Effect.scoped(zipped)) == (1, 2))
        #expect(try await Effect.run(Effect.scoped(sequenced)) == 1)
        #expect(log.entries == ["release", "release", "release", "first", "release"])
    }

    @Test("map, flatMap, as, asVoid, tap and flatten")
    func sequencing() async throws {
        let log = Log()
        let effect = Effect.succeed(2)
            .map { $0 * 3 }
            .flatMap { value in Effect.succeed(value + 1) }
            .tap { value in log.record("saw \(value)") }
        #expect(try await Effect.run(effect) == 7)
        #expect(try await Effect.run(effect.as("done")) == "done")
        #expect(try await Effect.run(effect.asVoid) == ())
        #expect(try await Effect.run(Effect.succeed(Effect.succeed(5)).flatten()) == 5)
        #expect(log.entries == ["saw 7", "saw 7", "saw 7"])
    }

    @Test("zip, zipLeft, zipRight and zipWith, sequential and concurrent")
    func zip() async throws {
        let left = Effect<Int, TestError, NoRequirements>.succeed(1)
        let right = Effect<String, TestError, NoRequirements>.succeed("a")
        for concurrent in [false, true] {
            let pair = try await Effect.run(left.zip(right, concurrent: concurrent))
            #expect(pair == (1, "a"))
            #expect(try await Effect.run(left.zipLeft(right, concurrent: concurrent)) == 1)
            #expect(try await Effect.run(left.zipRight(right, concurrent: concurrent)) == "a")
            let combined = left.zipWith(right, concurrent: concurrent) { "\($1)\($0)" }
            #expect(try await Effect.run(combined) == "a1")
        }
        let failed = left.zip(Effect<String, TestError, NoRequirements>.fail(TestError("z")))
        #expect(await runExit(failed).cause?.firstError == TestError("z"))
    }

    @Test("when and unless run the effect only on their condition")
    func whenAndUnless() async throws {
        let effect = Effect<Int, Never, NoRequirements>.succeed(1)
        #expect(try await Effect.run(effect.when(.succeed(true))) == 1)
        #expect(try await Effect.run(effect.when(.succeed(false))) == nil)
        #expect(try await Effect.run(effect.unless(.succeed(false))) == 1)
        #expect(try await Effect.run(effect.unless(.succeed(true))) == nil)
    }

    @Test("failure widening: Never to a typed failure, and any failure to any Error")
    func widenFailure() async {
        let pure = Effect.succeed(1)
        let typed: Effect<Int, TestError, NoRequirements> = pure.widenFailure()
        let explicit = pure.widenFailure(to: TestError.self)
        let erased: Effect<Int, any Error, NoRequirements> = typed.widenFailure()
        let combined = typed.flatMap { _ in explicit }.flatMap { _ in
            Effect<Int, TestError, NoRequirements>.fail(TestError("w"))
        }
        #expect(await runExit(combined.widenFailure()).cause?.firstError is TestError)
        #expect(await runExit(erased).shape == "Success(1)")
    }

    @Test("widen adds requirements without changing what runs")
    func widenRequirements() async throws {
        let effect: Effect<Int, Never, any ProvidesScope> = Effect.succeed(1).widen { $0 }
        #expect(try await Effect.run(Effect.scoped(effect)) == 1)
    }
}
