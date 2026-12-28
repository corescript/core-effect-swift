import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `Effect.test.ts`: `describe("all")`, `describe("partition")` and the
/// race cases of `describe("interrupted work cleanup")`.
@Suite("Effect concurrency")
struct ConcurrencyTests {
    @Test("all tuple")
    func allTuple() async throws {
        let results = try await value(
            Effect.all([.succeed(1), .succeed(2), .succeed(3)]),
            as: [Any].self
        )
        #expect(results.compactMap { $0 as? Int } == [1, 2, 3])
    }

    @Test("all tuple result mode", arguments: [Concurrency.sequential, .unbounded])
    func allResultMode(_ concurrency: Concurrency) async throws {
        let log = Log()
        let results = try await value(
            Effect.all(
                [
                    log.record("1").as(1), log.record("2").andThen(.fail("boom")),
                    log.record("3").as(3),
                ],
                concurrency: concurrency,
                mode: .result
            ),
            as: [Any].self
        )
        #expect(Set(log.entries) == ["1", "2", "3"])
        #expect(
            results.compactMap { ($0 as? Exit)?.shape } == [
                "Success(1)", #"Failure(Fail("boom"))"#, "Success(3)",
            ]
        )
    }

    @Test(
        "all validate mode collects every typed error",
        arguments: [Concurrency.sequential, .unbounded]
    )
    func allValidateMode(_ concurrency: Concurrency) async throws {
        let success = try await value(
            Effect.all([.succeed(1), .succeed(2)], concurrency: concurrency, mode: .validate),
            as: [Any].self
        )
        #expect(success.compactMap { $0 as? Int } == [1, 2])
        let exit = await runExit(
            .all([.succeed(1), .fail("a"), .fail("b")], concurrency: concurrency, mode: .validate)
        )
        let errors = try #require(exit.cause?.firstError as? [Any?])
        #expect(errors.map { $0 as? String } == [nil, "a", "b"])
    }

    @Test("all concurrency interrupts started siblings on failure")
    func allInterruptsSiblings() async throws {
        let log = Log()
        let first = Deferred()
        let third = Deferred()
        func make(_ index: Int, _ started: Deferred) -> Effect {
            log.record("started \(index)").andThen(started.succeed(())).andThen(.never)
                .onInterrupt { _ in log.record("interrupted \(index)") }
        }
        let exit = await runExit(
            .all(
                [
                    make(1, first),
                    first.awaitValue.andThen(third.awaitValue).andThen(.fail("boom")),
                    make(3, third), make(4, Deferred()),
                ],
                concurrency: .bounded(3)
            )
        )
        #expect(exit.shape == #"Failure(Fail("boom"))"#)
        #expect(Set(log.entries) == ["started 1", "started 3", "interrupted 1", "interrupted 3"])
    }

    @Test("all bounded concurrency never runs more than the limit at once")
    func boundedConcurrencyLimit() async throws {
        let running = Ref(0)
        let peak = Ref(0)
        let work = Effect.yieldNow.andThen(
            running.updateAndGet { ($0 as! Int) + 1 }.flatMap(as: Int.self) { now in
                peak.update { max($0 as! Int, now) }
            }
        )
        .andThen(.yieldNow).andThen(running.update { ($0 as! Int) - 1 })
        _ = try await run(.all(Array(repeating: work, count: 20), concurrency: .bounded(3)))
        #expect((peak.getSync() as? Int).map { $0 >= 1 && $0 <= 3 } == true)
    }

    @Test("inherit reads the CurrentConcurrency reference")
    func inheritConcurrency() async throws {
        let order = Log()
        let first = Deferred()
        let effect = Effect.all(
            [
                first.awaitValue.andThen(order.record("first")),
                order.record("second").andThen(first.succeed(())),
            ],
            concurrency: .inherit
        )
        _ = try await run(effect)
        #expect(order.entries == ["second", "first"])
        let sequential = Effect.all([order.record("a"), order.record("b")], concurrency: .inherit)
            .locally(References.currentConcurrency, Concurrency.sequential)
        _ = try await run(sequential)
        #expect(order.entries.suffix(2) == ["a", "b"])
    }

    @Test("partition collects only successes")
    func partitionSuccesses() async throws {
        let (passes, fails) = try await value(
            Effect.partition([0, 1, 2, 3, 4]) { item, _ in .succeed(item) },
            as: ([Any], [Any]).self
        )
        #expect(passes.compactMap { $0 as? Int } == [0, 1, 2, 3, 4])
        #expect(fails.isEmpty)
    }

    @Test("partition collects only failures")
    func partitionFailures() async throws {
        let (passes, fails) = try await value(
            Effect.partition([0, 1, 2, 3, 4]) { item, _ in .fail(item) },
            as: ([Any], [Any]).self
        )
        #expect(passes.isEmpty)
        #expect(fails.compactMap { $0 as? Int } == [0, 1, 2, 3, 4])
    }

    @Test("partition supports concurrency option", arguments: [Concurrency.sequential, .unbounded])
    func partitionMixed(_ concurrency: Concurrency) async throws {
        let (passes, fails) = try await value(
            Effect.partition([0, 1, 2, 3, 4, 5], concurrency: concurrency) { item, _ in
                (item as! Int).isMultiple(of: 2) ? .fail(item) : .succeed(item)
            },
            as: ([Any], [Any]).self
        )
        #expect(passes.compactMap { $0 as? Int } == [1, 3, 5])
        #expect(fails.compactMap { $0 as? Int } == [0, 2, 4])
    }

    private static let races: [(String, @Sendable (Effect, Effect) -> Effect)] = [
        ("race", { Effect.race($0, $1) }),
        ("raceFirst", { Effect.raceFirst($0, $1) }),
        ("raceAll", { Effect.raceAll([$0, $1]) }),
    ]

    @Test("race waits for asynchronous finalizers")
    func raceWaitsForFinalizers() async throws {
        for (name, race) in Self.races {
            let started = Deferred()
            let cleaning = Deferred()
            let release = Deferred()
            let worker = started.succeed(()).andThen(.never)
                .ensuring(cleaning.succeed(()).andThen(release.awaitValue))
            let winner = started.awaitValue.as("winner")
            let fiber = Effect.runFork(race(worker, winner).exit)
            _ = try await run(cleaning.awaitValue)
            #expect(fiber.poll() == nil, "\(name)")
            release.open()
            let exit = try #require(await fiber.awaitExit().result.get() as? Exit)
            #expect(exit.shape == #"Success("winner")"#, "\(name)")
        }
    }

    @Test("all and forEach wait for asynchronous finalizers")
    func allWaitsForFinalizers() async throws {
        let started = Deferred()
        let cleaning = Deferred()
        let release = Deferred()
        let worker = started.succeed(()).andThen(.never)
            .ensuring(cleaning.succeed(()).andThen(release.awaitValue))
        let failure = started.awaitValue.andThen(.fail("failure"))
        let fiber = Effect.runFork(.all([worker, failure], concurrency: .bounded(2)))
        _ = try await run(cleaning.awaitValue)
        #expect(fiber.poll() == nil)
        release.open()
        #expect(await fiber.awaitExit().shape == #"Failure(Fail("failure"))"#)
    }

    @Test("race ignores a failing contender and fails only when both fail")
    func raceFailures() async throws {
        let gate = Deferred()
        let fiber = Effect.runFork(.race(.fail("left"), gate.awaitValue.as("right")))
        gate.open()
        #expect(try await fiber.awaitExit().value() as? String == "right")
        let both = await runExit(.race(.fail("left"), .fail("right")))
        #expect(both.cause?.failures.count == 2)
    }

    @Test("raceFirst ends with the first outcome, success or failure")
    func raceFirstTakesFailure() async {
        let exit = await runExit(.raceFirst(.fail("first"), .never))
        #expect(exit.shape == #"Failure(Fail("first"))"#)
    }

    @Test("race takes the first success and interrupts the loser")
    func raceInterruptsLoser() async throws {
        let log = Log()
        let result = try await value(
            .race(
                Effect.never.onInterrupt { _ in log.record("loser interrupted") },
                .succeed("winner")
            ),
            as: String.self
        )
        #expect(result == "winner")
        #expect(log.entries == ["loser interrupted"])
    }
}
