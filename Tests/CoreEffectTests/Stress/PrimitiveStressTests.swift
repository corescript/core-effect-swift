import CoreEffect
import Testing

/// Gate 4: fibers contend on a Ref, a Deferred, semaphores and a latch across threads while
/// others are interrupted mid-wait; no update, completion or permit may be lost, and every
/// waiter must end.
@Suite("Stress: Ref, Deferred, Semaphore and Latch", .timeLimit(.minutes(1)))
struct PrimitiveStressTests {
    @Test("concurrent Ref updates never lose an increment")
    func refUpdatesAreAtomic() async throws {
        let ref = Ref(0)
        let workers = (0..<16).map { _ in
            Effect.forEachDiscarding(Array(0..<5000)) { _, _ in ref.increment }
        }
        _ = try await run(.all(workers, concurrency: .unbounded))
        #expect(ref.intValue == 80_000)
    }

    @Test("a deferred completes once for racing completers and waiters")
    func deferredCompletesOnce() async throws {
        var shuffle = Shuffle(seed: 11)
        for _ in 0..<100 {
            let deferred = Deferred()
            let waiters = (0..<32).map { _ in Effect.runFork(deferred.awaitValue) }
            for waiter in waiters {
                if shuffle.below(3) == 0 { waiter.interruptSync(as: nil) }
            }
            let completers = (0..<8).map { Effect.runFork(deferred.succeed($0)) }
            let wins = try await completers.asyncMap { try await value($0.join, as: Bool.self) }
            #expect(wins.filter { $0 }.count == 1)
            let winner = try await value(deferred.awaitValue, as: Int.self)
            for exit in await exits(of: waiters) {
                if case .success(let received) = exit {
                    #expect(received.value as? Int == winner)
                } else {
                    #expect(exit.cause?.hasInterruptsOnly == true)
                }
            }
        }
    }

    @Test("a semaphore never overcommits or leaks permits under interruption")
    func semaphoreConservesPermits() async throws {
        let semaphore = Semaphore(permits: 4)
        let inUse = Gauge()
        var shuffle = Shuffle(seed: 3)
        var fibers: [Fiber] = []
        for _ in 0..<2000 {
            let permits = shuffle.below(3) + 1
            let fiber = Effect.runFork(semaphore.withPermits(permits, occupy(permits, inUse)))
            if shuffle.below(3) == 0 { fiber.interruptSync(as: nil) }
            fibers.append(fiber)
        }
        _ = await exits(of: fibers)
        #expect(inUse.peak <= 4)
        #expect(inUse.value == 0)
        #expect(try await value(semaphore.takeIfAvailable(4), as: Bool.self))
    }

    @Test("a partitioned semaphore never overcommits or leaks permits under interruption")
    func partitionedSemaphoreConservesPermits() async throws {
        let semaphore = Semaphore.Partitioned(permits: 3)
        let inUse = Gauge()
        var shuffle = Shuffle(seed: 17)
        var fibers: [Fiber] = []
        for _ in 0..<2000 {
            let (key, permits) = (shuffle.below(4), shuffle.below(2) + 1)
            let guarded = semaphore.withPermits(permits, forKey: key, occupy(permits, inUse))
            let fiber = Effect.runFork(guarded)
            if shuffle.below(3) == 0 { fiber.interruptSync(as: nil) }
            fibers.append(fiber)
        }
        _ = await exits(of: fibers)
        #expect(inUse.peak <= 3)
        #expect(inUse.value == 0)
        #expect(try await value(semaphore.available, as: Int.self) == 3)
    }

    @Test("a latch lets every waiter through despite interruptions and releases")
    func latchLetsEveryWaiterThrough() async throws {
        let latch = Latch()
        let passed = Gauge()
        var shuffle = Shuffle(seed: 5)
        var waiters: [Fiber] = []
        for round in 0..<1024 {
            let waiter = Effect.runFork(latch.whenOpen(passed.adding()))
            if shuffle.below(3) == 0 { waiter.interruptSync(as: nil) }
            if round % 16 == 15 { _ = try await run(latch.release) }
            waiters.append(waiter)
            await Task.yield()
        }
        #expect(latch.openSync())
        let ends = await exits(of: waiters)
        #expect(ends.allSatisfy { $0.isSuccess || $0.cause?.hasInterruptsOnly == true })
        #expect(passed.value == ends.filter(\.isSuccess).count)
    }
}

/// An effect that counts `permits` in use while it runs, across an interruptible yield.
private func occupy(_ permits: Int, _ inUse: Gauge) -> Effect {
    .uninterruptibleMask { restore in
        inUse.adding(permits).andThen(restore(.yieldNow).ensuring(inUse.adding(-permits)))
    }
}
