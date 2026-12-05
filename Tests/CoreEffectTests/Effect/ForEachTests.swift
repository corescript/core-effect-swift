import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `Effect.test.ts`, `describe("forEach")`.
@Suite("Effect forEach")
struct ForEachTests {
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
}
