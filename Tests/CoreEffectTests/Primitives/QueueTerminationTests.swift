import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Queue.test.ts`: ending, failing and shutting
/// a queue down.
///
/// Upstream forks producers with `forkChild` and relies on JavaScript running them in fork
/// order; these ports start each producer immediately instead, which fixes the same order.
@Suite("Queue termination")
struct QueueTerminationTests {
    @Test("the final take delivers before a closing queue notifies its awaiters")
    func finalTakeDeliversFirst() async throws {
        let queue = Queue(capacity: 1)
        let worker = try await forkImmediately(queue.take)
        let awaiter = try await forkImmediately(queue.awaitTermination.andThen(worker.interrupt))
        #expect(queue.offerSync(41))
        #expect(queue.endSync())
        _ = try await run(awaiter.join)
        #expect(await worker.awaitExit().shape == "Success(41)")
    }

    @Test("interrupting a suspended offer after end withdraws its message")
    func interruptedOfferAfterEnd() async throws {
        let queue = Queue(capacity: 1)
        #expect(queue.offerSync(1))
        let producer = try await forkImmediately(queue.offer(2))
        #expect(producer.poll() == nil)
        #expect(queue.endSync())
        _ = try await run(producer.interrupt)
        #expect(try await ints(collect(queue)) == [1])
    }

    @Test("interrupting a suspended offerAll after end completes an empty queue")
    func interruptedOfferAllAfterEnd() async throws {
        let queue = Queue(capacity: 0)
        let producer = try await forkImmediately(queue.offerAll([1, 2]))
        #expect(producer.poll() == nil)
        #expect(queue.endSync())
        let awaiter = try await forkImmediately(queue.awaitTermination)
        #expect(awaiter.poll() == nil)
        _ = try await run(producer.interrupt)
        _ = try await run(awaiter.join)
        #expect(await runExit(queue.take).cause?.firstError is Cause.Done)
    }

    @Test("takeN drains an insufficient batch after end")
    func takeNDrainsAfterEnd() async throws {
        let queue = Queue()
        _ = queue.offerAllSync([1, 2])
        #expect(queue.endSync())
        #expect(try await ints(queue.take(min: 5, max: 5)) == [1, 2])
        #expect(await runExit(queue.take(min: 5, max: 5)).cause?.firstError is Cause.Done)
    }

    @Test("takeBetween drains a waiting batch on failure")
    func takeBetweenDrainsOnFailure() async throws {
        let queue = Queue()
        _ = queue.offerAllSync([1, 2])
        let taker = try await forkImmediately(queue.take(min: 5, max: 8))
        #expect(taker.poll() == nil)
        _ = try await run(queue.fail("boom"))
        #expect(try await ints(taker.join) == [1, 2])
        #expect(await runExit(queue.take(min: 5, max: 8)).shape == #"Failure(Fail("boom"))"#)
    }

    @Test("collect does not duplicate messages")
    func collectDoesNotDuplicate() async throws {
        let queue = Queue(capacity: 10)
        #expect(queue.offerSync(0))
        #expect(queue.endSync())
        #expect(try await ints(collect(queue)) == [0])
    }

    @Test("done completes takes")
    func doneCompletesTakes() async throws {
        let queue = Queue(capacity: 2)
        let fiber = try await forkImmediately(queue.takeAll)
        #expect(queue.endSync())
        #expect(await fiber.awaitExit().cause?.firstError is Cause.Done)
    }

    @Test("end")
    func end() async throws {
        let queue = Queue(capacity: 2)
        _ = try await forkImmediately(queue.offerAll([1, 2, 3, 4]))
        _ = try await forkImmediately(queue.offerAll([5, 6, 7, 8]))
        _ = try await forkImmediately(queue.offer(9))
        _ = try await forkImmediately(queue.end)
        #expect(try await ints(collect(queue)) == [1, 2, 3, 4, 5, 6, 7, 8, 9])
        _ = try await run(queue.awaitTermination)
        #expect(try await !value(queue.offer(10), as: Bool.self))
        #expect(try await ints(queue.offerAll([10, 11])) == [10, 11])
    }

    @Test("end with take")
    func endWithTake() async throws {
        let queue = Queue(capacity: 2)
        _ = try await forkImmediately(queue.offerAll([1, 2]))
        _ = try await forkImmediately(queue.offer(3))
        _ = try await forkImmediately(queue.end)
        for expected in 1...3 {
            #expect(try await value(queue.take, as: Int.self) == expected)
        }
        #expect(await runExit(queue.take).cause?.firstError is Cause.Done)
        _ = try await run(queue.awaitTermination)
        #expect(try await !value(queue.offer(10), as: Bool.self))
    }

    @Test("interrupt allows draining")
    func interruptAllowsDraining() async throws {
        let queue = Queue(capacity: 10)
        _ = queue.offerAllSync([1, 2, 3, 4, 5])
        #expect(try await value(queue.interrupt, as: Bool.self))
        #expect(try await !value(queue.offer(6), as: Bool.self))
        for expected in 1...5 {
            #expect(try await value(queue.take, as: Int.self) == expected)
        }
        #expect(await runExit(queue.take).hasInterrupts)
    }

    @Test("fail drains buffered values before failing takers")
    func failDrainsFirst() async throws {
        let queue = Queue(capacity: 2)
        _ = try await forkImmediately(queue.offerAll([1, 2, 3, 4]))
        _ = try await forkImmediately(queue.offer(5))
        _ = try await forkImmediately(queue.fail("boom"))
        #expect(try await ints(queue.takeAll) == [1, 2])
        #expect(try await ints(queue.takeAll) == [3, 4])
        #expect(try await ints(queue.takeAll) == [5])
        #expect(await runExit(queue.takeAll).shape == #"Failure(Fail("boom"))"#)
        #expect(await runExit(queue.awaitTermination).shape == #"Failure(Fail("boom"))"#)
        #expect(try await !value(queue.offer(6), as: Bool.self))
    }

    @Test("fail doesnt drop items")
    func failDoesNotDropItems() async throws {
        let queue = Queue(capacity: 2)
        _ = try await forkImmediately(queue.offerAll([1, 2, 3, 4]))
        _ = try await forkImmediately(queue.offer(5))
        _ = try await forkImmediately(queue.fail("boom"))
        var items: [Int] = []
        while case .success(let item) = await runExit(queue.take) {
            items.append(try item.unbox(as: Int.self))
        }
        #expect(items == [1, 2, 3, 4, 5])
        #expect(await runExit(queue.take).shape == #"Failure(Fail("boom"))"#)
    }

    @Test("shutdown")
    func shutdown() async throws {
        let queue = Queue(capacity: 2)
        _ = try await forkImmediately(queue.offerAll([1, 2, 3, 4]))
        _ = try await forkImmediately(queue.offerAll([5, 6, 7, 8]))
        _ = try await forkImmediately(queue.shutdown)
        #expect(await runExit(collect(queue)).hasInterrupts)
        #expect(await runExit(queue.awaitTermination).hasInterrupts)
        #expect(try await !value(queue.offer(10), as: Bool.self))
    }

    @Test("await waits for no items")
    func awaitWaitsForNoItems() async throws {
        let queue = Queue()
        let fiber = try await forkImmediately(queue.awaitTermination)
        #expect(queue.offerSync(1))
        #expect(queue.endSync())
        #expect(fiber.poll() == nil)
        #expect(try await ints(queue.takeAll) == [1])
        #expect(await runExit(queue.takeAll).cause?.firstError is Cause.Done)
        #expect(await fiber.awaitExit().isSuccess)
    }

    @Test("end preserves Done for take and excludes it from await")
    func endPreservesDone() async throws {
        let queue = Queue()
        let taker = try await forkImmediately(queue.take)
        let awaiter = try await forkImmediately(queue.awaitTermination)
        #expect(queue.endSync())
        #expect(await taker.awaitExit().cause?.firstError is Cause.Done)
        #expect(await awaiter.awaitExit().isSuccess)
    }

    @Test("await preserves non-Done failures")
    func awaitPreservesFailures() async throws {
        let queue = Queue()
        let fiber = try await forkImmediately(queue.awaitTermination)
        _ = try await run(queue.fail("boom"))
        #expect(await fiber.awaitExit().shape == #"Failure(Fail("boom"))"#)
    }

    @Test("clear preserves a defect merged with Done")
    func clearPreservesDefect() async throws {
        let queue = Queue()
        _ = try await run(
            queue.failCause(.combine(.failure(Cause.Done()), .defect("finalizer boom")))
        )
        #expect(await runExit(queue.clear).shape == #"Failure(Die("finalizer boom"))"#)
    }
}

/// An effect that takes every item from `queue` until it ends with ``Cause/Done`` and succeeds
/// with them as `[Any]`, as Effect's `Queue.collect` does.
func collect(_ queue: Queue) -> Effect {
    let collected = Ref([Any]())
    let batches = Effect.suspend { drain(queue, into: collected) }
    let isDone: @Sendable (Any) -> Bool = { $0 is Cause.Done }
    return batches.catchIf(isDone) { _ in collected.get }
}

private func drain(_ queue: Queue, into collected: Ref) -> Effect {
    queue.takeAll.flatMap { batch in
        let batch = Box(batch)
        return collected.update { try Box($0).unbox(as: [Any].self) + batch.unbox(as: [Any].self) }
            .andThen(.suspend { drain(queue, into: collected) })
    }
}
