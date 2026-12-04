import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Semaphore.test.ts`, `describe("Semaphore")`.
///
/// Upstream drives timing with `TestClock` and custom schedulers; these ports order the same
/// events with deferreds and with ``ManualExecutor``.
@Suite("Semaphore")
struct SemaphoreTests {
    @Test("take admits requests in FIFO order when a holder immediately reacquires")
    func takeAdmitsInOrder() async throws {
        let semaphore = Semaphore(permits: 1)
        let log = Log()
        _ = try await run(semaphore.take(1))
        let others = try await (1...3).asyncMap { ticket in
            try await forkImmediately(
                semaphore.take(1).andThen(log.record("\(ticket)")).andThen(semaphore.release(1))
            )
        }
        _ = try await run(semaphore.release(1))
        let holder = try await forkImmediately(semaphore.take(1).andThen(log.record("holder")))
        for other in others { _ = await other.awaitExit() }
        _ = await holder.awaitExit()
        #expect(log.entries == ["1", "2", "3", "holder"])
    }

    @Test("admits queued requests covered by a release in one dispatcher turn")
    func releaseAdmitsEveryCoveredRequest() async throws {
        let semaphore = Semaphore(permits: 2)
        _ = try await run(semaphore.take(2))
        let waiters = try await (0..<2).asyncMap { _ in try await forkImmediately(semaphore.take(1))
        }
        #expect(waiters.allSatisfy { $0.poll() == nil })
        _ = try await run(semaphore.release(2))
        for waiter in waiters { #expect(try await value(waiter.join, as: Int.self) == 1) }
    }

    @Test("a smaller request overtakes a larger one that does not fit")
    func smallerRequestOvertakes() async throws {
        let semaphore = Semaphore(permits: 2)
        _ = try await run(semaphore.take(1))
        let large = try await forkImmediately(semaphore.take(2))
        #expect(try await value(semaphore.take(1), as: Int.self) == 1)
        #expect(large.poll() == nil)
        _ = try await run(semaphore.release(2))
        #expect(try await value(large.join, as: Int.self) == 2)
    }

    @Test("take interruption does not leak permits")
    func takeInterruptionDoesNotLeak() async throws {
        let executor = ManualExecutor()
        let semaphore = Semaphore(permits: 0)
        let waiter = Effect.runFork(semaphore.take(1), executor: executor)
        executor.drain()
        _ = try await run(semaphore.release(1))
        waiter.interruptSync(as: nil)
        executor.drain()
        #expect(await waiter.wasInterrupted)
        let result = try await run(semaphore.withPermitsIfAvailable(1, .void))
        #expect(unwrapped(result) != nil)
    }

    @Test("withPermits interruption does not leak permits")
    func withPermitsInterruptionDoesNotLeak() async throws {
        let semaphore = Semaphore(permits: 1)
        let acquired = Ref(false)
        let waiter = try await forkImmediately(semaphore.withPermits(2, acquired.set(true)))
        #expect(waiter.poll() == nil)
        _ = try await run(waiter.interrupt)
        #expect(acquired.getSync() as? Bool == false)
        #expect(unwrapped(try await run(semaphore.withPermitsIfAvailable(1, .void))) != nil)
        _ = try await run(semaphore.withPermits(1, acquired.set(true)))
        #expect(acquired.getSync() as? Bool == true)
    }

    @Test("withPermits releases its permits however the effect ends")
    func withPermitsAlwaysReleases() async throws {
        let semaphore = Semaphore(permits: 1)
        #expect(await runExit(semaphore.withPermits(1, .fail("boom"))).isFailure)
        #expect(await runExit(semaphore.withPermits(1, .die("defect"))).hasDefects)
        let holder = try await forkImmediately(semaphore.withPermits(1, .never))
        _ = try await run(holder.interrupt)
        #expect(try await value(semaphore.takeIfAvailable(1), as: Bool.self))
    }

    @Test("takeIfAvailable acquires permits when they are available")
    func takeIfAvailable() async throws {
        let semaphore = Semaphore(permits: 2)
        #expect(try await value(semaphore.takeIfAvailable(2), as: Bool.self))
        #expect(try await !value(semaphore.takeIfAvailable(1), as: Bool.self))
        #expect(try await value(semaphore.release(2), as: Int.self) == 2)
    }

    @Test("takeIfAvailable returns immediately when permits are unavailable")
    func takeIfAvailableReturnsAtOnce() async throws {
        let semaphore = Semaphore(permits: 1)
        _ = try await run(semaphore.take(1))
        #expect(try await !value(semaphore.takeIfAvailable(1), as: Bool.self))
        _ = try await run(semaphore.release(1))
        #expect(try await value(semaphore.takeIfAvailable(1), as: Bool.self))
    }

    @Test("takeScoped holds permits until the scope closes")
    func takeScopedHoldsPermits() async throws {
        let semaphore = Semaphore(permits: 2)
        let scope = Scope()
        _ = try await run(semaphore.takeScoped(2).providingService(Scope.id, scope))
        #expect(try await !value(semaphore.takeIfAvailable(1), as: Bool.self))
        _ = try await run(scope.close(.void))
        #expect(try await value(semaphore.takeIfAvailable(2), as: Bool.self))
    }

    @Test("takeScoped takes no permits when interrupted while waiting")
    func takeScopedInterrupted() async throws {
        let semaphore = Semaphore(permits: 1)
        _ = try await run(semaphore.take(1))
        let waiter = try await forkImmediately(
            semaphore.takeScoped(1).providingService(Scope.id, Scope())
        )
        _ = try await run(waiter.interrupt)
        _ = try await run(semaphore.release(1))
        #expect(try await value(semaphore.takeIfAvailable(1), as: Bool.self))
    }

    @Test("module-level combinators delegate to the instance api")
    func operations() async throws {
        let semaphore = Semaphore(permits: 1)
        #expect(try await value(semaphore.take(1), as: Int.self) == 1)
        #expect(try await value(semaphore.release(1), as: Int.self) == 1)
        _ = try await run(semaphore.resize(permits: 2))
        #expect(try await value(semaphore.withPermit(.succeed(1)), as: Int.self) == 1)
        #expect(try await value(semaphore.withPermits(2, .succeed(2)), as: Int.self) == 2)
        let available = try await run(semaphore.withPermitsIfAvailable(1, .succeed("ok")))
        #expect(unwrapped(available) as? String == "ok")
        #expect(try await value(semaphore.releaseAll, as: Int.self) == 2)
    }

    @Test("resize lets waiters through when it adds permits")
    func resizeAddsPermits() async throws {
        let semaphore = Semaphore(permits: 1)
        _ = try await run(semaphore.take(1))
        let waiter = try await forkImmediately(semaphore.take(1))
        _ = try await run(semaphore.resize(permits: 2))
        #expect(try await value(waiter.join, as: Int.self) == 1)
    }
}
