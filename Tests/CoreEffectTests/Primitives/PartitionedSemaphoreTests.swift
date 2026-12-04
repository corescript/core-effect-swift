import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/PartitionedSemaphore.test.ts` and the
/// partitioned cases of `Semaphore.test.ts`.
///
/// Upstream holds permits across `TestClock` sleeps; these ports hold them until a deferred
/// opens, and run order-sensitive cases on a ``FIFOExecutor`` so resumptions run in grant order.
@Suite("Semaphore.Partitioned")
struct PartitionedSemaphoreTests {
    @Test("multi-permit waiters in different partitions do not deadlock")
    func multiPermitWaitersDoNotDeadlock() async throws {
        let semaphore = Semaphore.Partitioned(permits: 2)
        let log = Log()
        _ = try await run(semaphore.take(2, forKey: "holder"))
        let waiters = try await ["x", "y"].asyncMap { key in
            try await forkImmediately(semaphore.withPermits(2, forKey: key, log.record(key)))
        }
        _ = try await run(semaphore.release(2))
        for waiter in waiters { _ = await waiter.awaitExit() }
        #expect(log.entries == ["x", "y"])
        #expect(try await value(semaphore.available, as: Int.self) == 2)
    }

    @Test("a resumed waiter can immediately reacquire released permits")
    func resumedWaiterReacquires() async throws {
        let semaphore = Semaphore.Partitioned(permits: 1)
        _ = try await run(semaphore.take(1, forKey: "holder"))
        let waiter = try await forkImmediately(
            semaphore.take(1, forKey: "waiter")
                .andThen(semaphore.release(1))
                .flatMap { released in
                    let released = Box(released)
                    return semaphore.available.flatMap { available in
                        let available = Box(available)
                        return semaphore.withPermitsIfAvailable(1, .succeed("ok")).map {
                            reacquired in
                            [released.value, available.value, unwrapped(reacquired) as Any]
                        }
                    }
                }
        )
        _ = try await run(semaphore.release(1))
        let results = try await value(waiter.join, as: [Any].self)
        #expect(results[0] as? Int == 1)
        #expect(results[1] as? Int == 1)
        #expect(results[2] as? String == "ok")
        #expect(try await value(semaphore.available, as: Int.self) == 1)
    }

    @Test("drains a long queue of synchronous withPermit tasks")
    func drainsLongQueue() async throws {
        let semaphore = Semaphore.Partitioned(permits: 1)
        let completed = Ref(0)
        _ = try await run(semaphore.take(1, forKey: "holder"))
        let tasks = try await (0..<1000).asyncMap { index in
            try await forkImmediately(
                semaphore.withPermit(forKey: index, completed.update { ($0 as! Int) + 1 })
            )
        }
        _ = try await run(semaphore.release(1))
        for task in tasks { _ = await task.awaitExit() }
        #expect(completed.getSync() as? Int == 1000)
        #expect(try await value(semaphore.available, as: Int.self) == 1)
    }

    @Test("zero permits run immediately")
    func zeroPermits() async throws {
        let semaphore = Semaphore.Partitioned(permits: 1)
        #expect(
            try await value(semaphore.withPermits(0, forKey: "a", .succeed(1)), as: Int.self) == 1
        )
        #expect(try await value(semaphore.available, as: Int.self) == 1)
    }

    @Test("withPermitsIfAvailable does not block or run when unavailable")
    func withPermitsIfAvailableUnavailable() async throws {
        let semaphore = Semaphore.Partitioned(permits: 1)
        let ran = Ref(false)
        _ = try await run(semaphore.take(1, forKey: "a"))
        let result = try await run(semaphore.withPermitsIfAvailable(1, ran.set(true)))
        #expect(unwrapped(result) == nil)
        #expect(ran.getSync() as? Bool == false)
    }

    @Test("interrupting a partially satisfied waiter releases all acquired permits")
    func interruptedPartialWaiterReleases() async throws {
        let semaphore = Semaphore.Partitioned(permits: 4)
        _ = try await run(semaphore.take(3, forKey: "a"))
        let waiter = try await forkImmediately(semaphore.take(3, forKey: "b"))
        _ = try await run(semaphore.release(1))
        #expect(try await value(semaphore.available, as: Int.self) == 0)
        _ = try await run(waiter.interrupt)
        #expect(try await value(semaphore.available, as: Int.self) == 2)
        _ = try await run(semaphore.release(2))
        #expect(try await value(semaphore.available, as: Int.self) == 4)
        _ = try await run(semaphore.take(4, forKey: "c"))
    }

    @Test("competing takes cannot acquire the same permit across scheduler yields")
    func competingTakes() async throws {
        for _ in 0..<20 {
            let semaphore = Semaphore.Partitioned(permits: 1)
            let first = Effect.runFork(semaphore.take(1, forKey: "first"))
            let second = Effect.runFork(semaphore.take(1, forKey: "second"))
            _ = try await run(Effect.raceFirst(first.join, second.join))
            let pending = [first, second].filter { $0.poll() == nil }
            #expect(pending.count == 1)
            #expect(try await value(semaphore.available, as: Int.self) == 0)
            _ = try await run(Fiber.interruptAll(pending))
        }
    }

    @Test("interrupting a resumed waiter preserves the next waiter", arguments: ["other", "same"])
    func interruptedResumedWaiter(key: String) async throws {
        let executor = ManualExecutor()
        let semaphore = Semaphore.Partitioned(permits: 1)
        _ = try await run(semaphore.take(1, forKey: "holder"))
        let first = Effect.runFork(semaphore.take(1, forKey: "same"), executor: executor)
        executor.drain()
        _ = try await run(semaphore.release(1))
        let next = Effect.runFork(semaphore.take(1, forKey: key), executor: executor)
        first.interruptSync(as: nil)
        executor.drain()
        #expect(await first.wasInterrupted)
        #expect(await next.awaitExit().isSuccess)
    }
}
