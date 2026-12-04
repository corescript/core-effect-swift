import Effect
import Testing

/// Typed constructors, ported from Effect 4.1.7 `Effect.test.ts` (`describe("fromOption")`,
/// `describe("fromResult")`, `describe("try")`, `suspend`, `callback`) and CS-0001 §3.
@Suite("Effect constructors")
struct ConstructorTests {
    @Test("constructors default to Never failures and no requirements")
    func defaults() async throws {
        let value: PureEffect<Int> = Effect.succeed(1)
        let failure: IOEffect<Never, TestError> = Effect.fail(TestError("e"))
        let computed: PureEffect<String> = Effect.sync { "computed" }
        #expect(try await Effect.run(value) == 1)
        #expect(try await Effect.run(computed) == "computed")
        #expect(await runExit(failure).shape == "Failure(Fail(TestError(e)))")
    }

    @Test("a contextual type selects any failure and requirements")
    func contextualTypes() async throws {
        func load() -> Effect<Int, TestError, NoRequirements> { .succeed(2) }
        let failing: Effect<Int, TestError, NoRequirements> = .fail(TestError("f"))
        #expect(try await Effect.run(load()) == 2)
        #expect(await runExit(failing).cause?.firstError == TestError("f"))
    }

    @Test("suspend treats a thrown value as a defect")
    func tryOrDie() async {
        let exit = await runExit(Effect.tryOrDie { () throws -> Int in throw TestError("boom") })
        #expect(exit.shape == "Failure(Die(TestError(boom)))")
    }

    @Test("suspend builds the effect each time it runs")
    func suspendIsLazy() async throws {
        let log = Log()
        let effect = Effect<Int, Never, NoRequirements>.suspend {
            log.append("built")
            return .succeed(log.entries.count)
        }
        #expect(log.entries.isEmpty)
        #expect(try await Effect.run(effect) == 1)
        #expect(try await Effect.run(effect) == 2)
    }

    @Test("try maps thrown values into typed failures")
    func tryTypedFailure() async {
        let exit = await runExit(
            Effect.try { () throws(TestError) -> Int in throw TestError("thrown") }
        )
        #expect(exit.cause?.firstError == TestError("thrown"))
        let untyped = await runExit(Effect.try { () throws -> Int in throw TestError("any") })
        #expect(untyped.cause?.firstError as? TestError == TestError("any"))
    }

    @Test("async bridges a Swift async function with typed throws")
    func asyncBridge() async throws {
        let value = Effect.async { () async throws(TestError) -> Int in
            await Task.yield()
            return 5
        }
        #expect(try await Effect.run(value) == 5)
        let failure = Effect.async { () async throws(TestError) -> Int in throw TestError("a") }
        #expect(await runExit(failure).cause?.firstError == TestError("a"))
    }

    @Test("callback can branch over sync/async")
    func callback() async throws {
        let immediate = Effect<Int, TestError, NoRequirements>.callback { resume in
            resume(.succeed(1))
            return nil
        }
        let later = Effect<Int, TestError, NoRequirements>.callback { resume in
            Task { resume(.fail(TestError("later"))) }
            return nil
        }
        #expect(try await Effect.run(immediate) == 1)
        #expect(await runExit(later).cause?.firstError == TestError("later"))
    }

    @Test("from a some, from a none with a custom error")
    func fromOptional() async throws {
        let some = Effect(optional: 1, orFailWith: TestError("missing"))
        let none = Effect(optional: Int?.none, orFailWith: TestError("missing"))
        #expect(try await Effect.run(some) == 1)
        #expect(await runExit(none).cause?.firstError == TestError("missing"))
    }

    @Test("from a success, from a failure")
    func fromResult() async throws {
        #expect(try await Effect.run(Effect(result: Result<Int, TestError>.success(1))) == 1)
        let failure = Effect(result: Result<Int, TestError>.failure(TestError("r")))
        #expect(await runExit(failure).cause?.firstError == TestError("r"))
    }

    @Test("die, interrupt and never")
    func terminal() async {
        #expect(await runExit(Effect.die(TestError("d"))).shape == "Failure(Die(TestError(d)))")
        #expect(await runExit(Effect.interrupt).cause?.hasInterruptsOnly == true)
        let raced = Effect.raceFirst(Effect<Int, Never, NoRequirements>.never, Effect.succeed(1))
        #expect(await runExit(raced).shape == "Success(1)")
    }

    @Test("fiberID and yield")
    func fiberID() async throws {
        let ids = Effect.yield().andThen(Effect.fiberID).zip(Effect.fiberID)
        let (first, second) = try await Effect.run(ids)
        #expect(first == second)
    }

    @Test("Effect.fn runs the function's effect in a span named after it")
    func fn() async throws {
        let find = Effect.fn("findCart") { (id: Int) in
            id > 0 ? Effect<Int, TestError, NoRequirements>.succeed(id) : .fail(TestError("bad"))
        }
        #expect(try await Effect.run(find(3)) == 3)
        let report = try #require(await runExit(find(0)).cause).formattedDescription()
        #expect(report.contains("at findCart (EffectTests/ConstructorTests.swift:"))
    }
}
