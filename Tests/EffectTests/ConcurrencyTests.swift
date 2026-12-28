import Effect
import Testing

/// Typed concurrency combinators (CS-0001 §3 "Concurrency"), ported from Effect 4.1.7
/// `Effect.test.ts` (`describe("all")`, `describe("forEach")`, `describe("partition")`,
/// `describe("validate")`, races).
@Suite("Typed concurrency")
struct ConcurrencyTests {
    private typealias IntEffect = Effect<Int, TestError, NoRequirements>

    @Test("iterable")
    func allIterable() async throws {
        let effects = (1...3).map { IntEffect.succeed($0) }
        for concurrency in [Concurrency.sequential, .bounded(2), .unbounded, .inherit] {
            #expect(
                try await Effect.run(Effect.all(effects, concurrency: concurrency)) == [1, 2, 3]
            )
        }
    }

    @Test("tuple")
    func allTuple() async throws {
        let tuple = Effect.all(
            Effect<Int, TestError, NoRequirements>.succeed(1),
            Effect<String, TestError, NoRequirements>.succeed("a"),
            Effect<Bool, TestError, NoRequirements>.succeed(true),
            concurrency: .unbounded
        )
        let (number, text, flag) = try await Effect.run(tuple)
        #expect(number == 1 && text == "a" && flag)
    }

    @Test("tuple result mode")
    func allResultMode() async throws {
        let effects = [IntEffect.succeed(1), .fail(TestError("e")), .succeed(3)]
        let results = try await Effect.run(Effect.all(effects, mode: .result))
        #expect(try results[0].get() == 1)
        #expect(throws: TestError("e")) { try results[1].get() }
        #expect(try results[2].get() == 3)
    }

    @Test("accumulates all failures")
    func allValidateMode() async throws {
        let effects = [IntEffect.fail(TestError("a")), .succeed(2), .fail(TestError("c"))]
        let exit = await runExit(Effect.all(effects, concurrency: .unbounded, mode: .validate))
        #expect(exit.cause?.firstError?.failures == [TestError("a"), nil, TestError("c")])
        let passing = Effect.all([IntEffect.succeed(1), .succeed(2)], mode: .validate)
        #expect(try await Effect.run(passing) == [1, 2])
    }

    @Test("concurrency interrupts started siblings on failure")
    func allInterruptsSiblings() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let effects = [
            started.succeed(()).andThen(IntEffect.never).onInterrupt { _ in
                log.record("interrupted")
            },
            started.awaitValue.andThen(IntEffect.fail(TestError("boom"))),
        ]
        let exit = await runExit(Effect.all(effects, concurrency: .unbounded))
        #expect(exit.cause?.firstError == TestError("boom"))
        #expect(log.entries == ["interrupted"])
    }

    @Test("forEach sequential, unbounded and bounded")
    func forEach() async throws {
        for concurrency in [Concurrency.sequential, .unbounded, .bounded(2)] {
            let doubled = Effect.forEach(1...4, concurrency: concurrency) {
                IntEffect.succeed($0 * 2)
            }
            #expect(try await Effect.run(doubled) == [2, 4, 6, 8])
        }
        #expect(try await Effect.run(Effect.forEach([Int]()) { IntEffect.succeed($0) }) == [])
    }

    @Test("forEachDiscarding runs every effect and succeeds with ()")
    func forEachDiscarding() async throws {
        let ref = Ref(0)
        try await Effect.run(Effect.forEachDiscarding(1...4) { value in ref.update { $0 + value } })
        #expect(ref.getSync() == 10)
    }

    @Test("collects successes and failures")
    func partition() async throws {
        let split = Effect.partition(0..<6, concurrency: .unbounded) { value in
            value.isMultiple(of: 2) ? IntEffect.succeed(value) : .fail(TestError("\(value)"))
        }
        let (values, failures) = try await Effect.run(split)
        #expect(values == [0, 2, 4])
        #expect(failures == [TestError("1"), TestError("3"), TestError("5")])
    }

    @Test("race takes the first success and interrupts the loser")
    func race() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let loser = started.succeed(()).andThen(IntEffect.never).onInterrupt { _ in
            log.record("loser interrupted")
        }
        let winner = started.awaitValue.andThen(IntEffect.succeed(2))
        #expect(try await Effect.run(Effect.race(loser, winner)) == 2)
        #expect(log.entries == ["loser interrupted"])
        let bothFail = Effect.race(IntEffect.fail(TestError("a")), IntEffect.fail(TestError("b")))
        #expect(await runExit(bothFail).cause?.failures.count == 2)
    }

    @Test("raceAll and raceFirst")
    func raceAllAndFirst() async throws {
        let effects = [IntEffect.never, .fail(TestError("x")), .succeed(3)]
        #expect(try await Effect.run(Effect.raceAll(effects)) == 3)
        let first = Effect.raceFirst(IntEffect.fail(TestError("first")), IntEffect.never)
        #expect(await runExit(first).cause?.firstError == TestError("first"))
    }

    @Test("ScopedEffect.all and forEach keep their finalizers in the current scope")
    func scopedAll() async throws {
        let log = Log()
        @Sendable func resource(_ name: String) -> ScopedEffect<String, Never, NoRequirements> {
            Effect.acquireRelease(acquire: log.record("acquire \(name)").as(name)) { _, _ in
                log.record("release \(name)")
            }
        }
        let all = ScopedEffect.all([resource("a"), resource("b")])
            .tap { _ in log.record("use") }
        #expect(try await Effect.run(Effect.scoped(all)) == ["a", "b"])
        let each = ScopedEffect.forEach(["c"]) { resource($0) }
        #expect(try await Effect.run(Effect.scoped(each)) == ["c"])
        #expect(
            log.entries == [
                "acquire a", "acquire b", "use", "release b", "release a", "acquire c", "release c",
            ]
        )
    }

    @Test("inherit reads the CurrentConcurrency reference")
    func inheritReference() async throws {
        let concurrency = Effect.reference(References.CurrentConcurrency.self)
            .locally(References.CurrentConcurrency.self, .bounded(3))
        #expect(try await Effect.run(concurrency) == .bounded(3))
        #expect(
            try await Effect.run(Effect.reference(References.CurrentConcurrency.self)) == .unbounded
        )
    }
}
