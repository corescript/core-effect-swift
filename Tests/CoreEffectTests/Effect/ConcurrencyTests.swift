import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `Effect.test.ts`: `describe("forEach")`, `describe("all")`,
/// `describe("partition")` and the race cases of `describe("interrupted work cleanup")`.
@Suite("Effect concurrency")
struct ConcurrencyTests {
    @Test(
        "forEach sequential",
        arguments: [Concurrency.sequential, .unbounded, .bounded(2), .inherit]
    )
    func forEachKeepsOrder(_ concurrency: Concurrency) async throws {
        let results = try await value(
            Effect.forEach([1, 2, 3, 4, 5], concurrency: concurrency) { item, _ in .succeed(item) },
            as: [Any].self
        )
        #expect(results.compactMap { $0 as? Int } == [1, 2, 3, 4, 5])
    }

    @Test("forEach length = 0", arguments: [Concurrency.sequential, .unbounded])
    func forEachEmpty(_ concurrency: Concurrency) async throws {
        let results = try await value(
            Effect.forEach([], concurrency: concurrency) { item, _ in .succeed(item) },
            as: [Any].self
        )
        #expect(results.isEmpty)
    }

    @Test("forEach passes each item's index")
    func forEachIndices() async throws {
        let results = try await value(
            Effect.forEach(["a", "b", "c"]) { item, index in .succeed("\(index)\(item)") },
            as: [Any].self
        )
        #expect(results.compactMap { $0 as? String } == ["0a", "1b", "2c"])
    }

    @Test("forEach preserves interruption when a child cleanup dies")
    func childCleanupDefect() async throws {
        let started = Deferred()
        let fiber = try await forkImmediately(
            .forEach([0, 1], concurrency: .bounded(2)) { item, _ in
                (item as? Int) == 0
                    ? started.succeed(()).andThen(.callback { _ in .die("cleanup defect") })
                    : .never
            }
        )
        _ = try await run(started.awaitValue)
        let exit = try await value(fiber.interrupt, as: Exit.self)
        #expect(exit.hasInterrupts)
        #expect(exit.cause?.defects.contains { $0 as? String == "cleanup defect" } == true)
    }

    @Test("forEach preserves a recorded sibling failure on external interruption")
    func siblingFailureOnExternalInterruption() async throws {
        let started = Deferred()
        let cleanupStarted = Deferred()
        let releaseCleanup = Deferred()
        let fiber = try await forkImmediately(
            .forEach([0, 1], concurrency: .bounded(2)) { item, _ in
                (item as? Int) == 0
                    ? started.succeed(()).andThen(.never).onInterrupt { _ in
                        cleanupStarted.succeed(()).andThen(releaseCleanup.awaitValue)
                    }
                    : started.awaitValue.andThen(.fail("sibling failure"))
            }
        )
        _ = try await run(cleanupStarted.awaitValue)
        fiber.interruptSync(as: nil)
        releaseCleanup.open()
        let exit = await fiber.awaitExit()
        #expect(exit.hasInterrupts)
        #expect(exit.cause?.firstError as? String == "sibling failure")
    }

    @Test("forEach elects typed failures when a concurrent sibling finalizer dies")
    func siblingFinalizerDefect() async {
        let exit = await runExit(
            .all(
                [Effect.never.ensuring(.die("cleanup defect")), .fail("error")],
                concurrency: .unbounded
            )
        )
        #expect(exit.shape == #"Failure(Die("error"), Die("cleanup defect"))"#)
    }

    @Test("forEach interrupts started workers when the mapper throws during initial pumping")
    func mapperThrowsDuringPumping() async throws {
        let interruptStarted = Deferred()
        let interruptFinished = Deferred()
        let fiber = try await forkImmediately(
            .forEach([0, 1], concurrency: .bounded(2)) { item, _ in
                guard (item as? Int) == 0 else { throw TestError("mapper defect") }
                return Effect.never.onInterrupt { _ in
                    interruptStarted.succeed(()).andThen(interruptFinished.awaitValue)
                }
            }
        )
        _ = try await run(interruptStarted.awaitValue)
        #expect(fiber.poll() == nil)
        interruptFinished.open()
        let exit = await fiber.awaitExit()
        #expect(exit.shape == "Failure(Die(TestError(mapper defect)))")
    }

    @Test("forEach preserves a sibling cleanup defect when the mapper throws")
    func mapperThrowsWithCleanupDefect() async {
        let log = Log()
        let exit = await runExit(
            .forEach([0, 1], concurrency: .bounded(2)) { item, _ in
                guard (item as? Int) == 0 else { throw TestError("mapper defect") }
                return .callback { _ in
                    log.record("cleaned up").andThen(.die(TestError("cleanup defect")))
                }
            }
        )
        #expect(log.entries == ["cleaned up"])
        #expect(
            exit.cause?.defects.compactMap { ($0 as? TestError)?.message }
                == ["mapper defect", "cleanup defect"]
        )
    }

    @Test("forEach interrupts started workers when observer-driven refill throws")
    func refillThrows() async throws {
        let release = Deferred()
        let interruptStarted = Deferred()
        let interruptFinished = Deferred()
        let fiber = try await forkImmediately(
            .forEach([0, 1, 2], concurrency: .bounded(2)) { item, _ in
                switch item as? Int {
                case 0: return release.awaitValue
                case 1:
                    return Effect.never.onInterrupt { _ in
                        interruptStarted.succeed(()).andThen(interruptFinished.awaitValue)
                    }
                default: throw TestError("refill defect")
                }
            }
        )
        release.open()
        _ = try await run(interruptStarted.awaitValue)
        #expect(fiber.poll() == nil)
        interruptFinished.open()
        #expect(await fiber.awaitExit().shape == "Failure(Die(TestError(refill defect)))")
    }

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
