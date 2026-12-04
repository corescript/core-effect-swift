import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Queue.test.ts`: the strategies, queues without
/// capacity and shutting down at once, plus CS-0001's fairness and interruption guarantees.
@Suite("Queue strategies")
struct QueueStrategyTests {
    @Test("offer dropping")
    func offerDropping() async throws {
        let queue = Queue(capacity: 2, strategy: .dropping)
        #expect(try await ints(queue.offerAll([1, 2, 3, 4])) == [3, 4])
        #expect(try await !value(queue.offer(5), as: Bool.self))
        #expect(try await ints(queue.takeAll) == [1, 2])
    }

    @Test("offer sliding")
    func offerSliding() async throws {
        let queue = Queue(capacity: 2, strategy: .sliding)
        #expect(try await ints(queue.offerAll([1, 2, 3, 4])).isEmpty)
        #expect(try await value(queue.offer(5), as: Bool.self))
        #expect(try await ints(queue.takeAll) == [4, 5])
    }

    @Test("offer sliding with zero capacity only hands off to waiting takers")
    func slidingZeroCapacity() async throws {
        let queue = Queue(capacity: 0, strategy: .sliding)
        #expect(try await value(queue.offer(0), as: Bool.self))
        #expect(queue.countSync() == 0)
        let taker = try await forkImmediately(queue.take)
        #expect(try await value(queue.offer(1), as: Bool.self))
        #expect(try await value(taker.join, as: Int.self) == 1)
    }

    @Test("a full suspending queue wakes a blocked offer when a take makes room")
    func backpressureWakesOffer() async throws {
        let queue = Queue(capacity: 1)
        #expect(queue.offerSync(1))
        let blocked = try await forkImmediately(queue.offer(2))
        #expect(blocked.poll() == nil)
        #expect(!queue.offerSync(3))
        #expect(try await value(queue.take, as: Int.self) == 1)
        #expect(try await value(blocked.join, as: Bool.self))
        #expect(try await ints(queue.takeAll) == [2])
    }

    @Test("bounded 0 capacity")
    func boundedZeroCapacity() async throws {
        let queue = Queue(capacity: 0)
        _ = try await forkImmediately(queue.offer(1))
        #expect(try await value(queue.take, as: Int.self) == 1)
        let fiber = try await forkImmediately(queue.take)
        #expect(try await value(queue.offer(2), as: Bool.self))
        #expect(try await value(fiber.join, as: Int.self) == 2)
    }

    @Test("zero-capacity offer after offerAll waits for another taker", arguments: [false, true])
    func zeroCapacityOfferWaits(batchOffer: Bool) async throws {
        let queue = Queue(capacity: 0)
        let taker = try await forkImmediately(queue.take)
        #expect(try await ints(queue.offerAll([1])).isEmpty)
        let producer = try await forkImmediately(batchOffer ? queue.offerAll([2]) : queue.offer(2))
        #expect(try await value(taker.join, as: Int.self) == 1)
        #expect(producer.poll() == nil)
        #expect(try await value(queue.take, as: Int.self) == 2)
        #expect(await producer.awaitExit().isSuccess)
    }

    @Test("zero-capacity offerAll drains in order and completes a closing queue")
    func zeroCapacityOfferAllDrains() async throws {
        let queue = Queue(capacity: 0)
        let producer = try await forkImmediately(queue.offerAll([1, 2, 3]))
        #expect(try await ints(queue.takeAll) == [1])
        #expect(queue.endSync())
        #expect(try await ints(queue.clear) == [2])
        #expect(unwrapped(try await run(queue.poll)) as? Int == 3)
        #expect(try await value(producer.join, as: [Any].self).isEmpty)
        #expect(await runExit(queue.awaitTermination).isSuccess)
    }

    @Test("shutdownUnsafe interrupts waiting takers synchronously")
    func shutdownInterruptsTakers() async throws {
        let queue = Queue()
        let taker = try await forkImmediately(queue.take)
        #expect(queue.shutdownSync())
        #expect(await taker.wasInterrupted)
    }

    @Test("shutdownUnsafe clears buffered messages and settles pending offers synchronously")
    func shutdownSettlesOffers() async throws {
        let queue = Queue(capacity: 1)
        #expect(queue.offerSync(1))
        let offerer = try await forkImmediately(queue.offer(2))
        #expect(queue.shutdownSync())
        #expect(queue.countSync() == 0)
        #expect(await offerer.awaitExit().shape == "Success(false)")
    }

    @Test("shutdownUnsafe resumes batch offers with their unaccepted suffix")
    func shutdownReturnsBatchSuffix() async throws {
        let queue = Queue(capacity: 1)
        let producer = try await forkImmediately(queue.offerAll([1, 2, 3]))
        #expect(try await value(queue.take, as: Int.self) == 1)
        #expect(queue.shutdownSync())
        #expect(try await ints(producer.join) == [3])
    }

    @Test("shutdownUnsafe returns true and preserves an existing failure")
    func shutdownPreservesFailure() async throws {
        let queue = Queue()
        #expect(queue.offerSync(1))
        #expect(queue.failCauseSync(.failure("boom")))
        #expect(queue.shutdownSync())
        #expect(await runExit(queue.take).shape == #"Failure(Fail("boom"))"#)
    }

    @Test("shutdownUnsafe returns false when already shut down")
    func shutdownTwice() async throws {
        let queue = Queue()
        #expect(queue.shutdownSync())
        #expect(!queue.shutdownSync())
        #expect(await runExit(queue.awaitTermination).hasInterrupts)
    }

    @Test("shutdown returns false and preserves a completed queue's failure")
    func shutdownAfterFailure() async throws {
        let queue = Queue()
        #expect(queue.failCauseSync(.failure("boom")))
        #expect(try await !value(queue.shutdown, as: Bool.self))
        #expect(await runExit(queue.take).shape == #"Failure(Fail("boom"))"#)
    }

    @Test("waiting takers are served oldest first")
    func takersAreServedInOrder() async throws {
        let queue = Queue()
        let takers = try await (0..<5).asyncMap { _ in try await forkImmediately(queue.take) }
        _ = queue.offerAllSync([0, 1, 2, 3, 4])
        for (index, taker) in takers.enumerated() {
            #expect(try await value(taker.join, as: Int.self) == index)
        }
    }

    @Test("waiting offers are admitted oldest first")
    func offersAreAdmittedInOrder() async throws {
        let queue = Queue(capacity: 1)
        #expect(queue.offerSync(0))
        for item in 1...4 { _ = try await forkImmediately(queue.offer(item)) }
        for expected in 0...4 {
            #expect(try await value(queue.take, as: Int.self) == expected)
        }
    }

    @Test("an item handed to an interrupted taker goes to the next taker")
    func handedItemGoesToNextTaker() async throws {
        let executor = ManualExecutor()
        let queue = Queue()
        let first = Effect.runFork(queue.take, executor: executor)
        let second = Effect.runFork(queue.take, executor: executor)
        executor.drain()
        #expect(queue.offerSync(1))
        first.interruptSync(as: nil)
        executor.drain()
        #expect(await first.wasInterrupted)
        #expect(await second.awaitExit().shape == "Success(1)")
        #expect(queue.countSync() == 0)
    }

    @Test("an item handed to an interrupted taker goes back to the queue")
    func handedItemGoesBack() async throws {
        let executor = ManualExecutor()
        let queue = Queue(capacity: 1)
        let taker = Effect.runFork(queue.take, executor: executor)
        executor.drain()
        #expect(queue.offerSync(1))
        #expect(!queue.offerSync(2))
        taker.interruptSync(as: nil)
        executor.drain()
        #expect(await taker.wasInterrupted)
        #expect(queue.countSync() == 1)
        #expect(try await value(queue.take, as: Int.self) == 1)
    }
}

extension Sequence {
    /// The results of `transform` applied to each element in order, awaiting each.
    func asyncMap<Result>(_ transform: (Element) async throws -> Result) async rethrows -> [Result]
    {
        var results: [Result] = []
        for element in self { results.append(try await transform(element)) }
        return results
    }
}
