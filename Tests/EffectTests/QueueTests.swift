import Effect
import Testing

/// Typed `Queue`, ported from Effect 4.1.7 `packages/effect/test/Queue.test.ts`: the erased tests
/// cover waiting, strategies and termination; these cover what the types add, the element type,
/// the typed failure a queue ends with, and `Done` for a queue that ends normally.
///
/// Upstream forks producers with `forkChild` and relies on JavaScript running them in fork
/// order; these ports start each producer immediately instead, which fixes the same order.
@Suite("Queue (typed)")
struct QueueTests {
    @Test("end")
    func end() async throws {
        let queue = Queue<Int, Done<Void>>(capacity: 2)
        _ = try await forkImmediately(queue.offerAll([1, 2, 3, 4]))
        _ = try await forkImmediately(queue.offerAll([5, 6, 7, 8]))
        _ = try await forkImmediately(queue.offer(9))
        _ = try await forkImmediately(queue.end)
        #expect(await drain(queue) == [1, 2, 3, 4, 5, 6, 7, 8, 9])
        let terminated: Effect<Void, Never, NoRequirements> = queue.awaitTermination
        #expect(try await Effect.run(terminated) == ())
        #expect(try await Effect.run(queue.offer(10)) == false)
        #expect(try await Effect.run(queue.offerAll([10, 11])) == [10, 11])
    }

    @Test("end with take")
    func endWithTake() async throws {
        let queue = Queue<Int, Done<Void>>(capacity: 2)
        _ = try await forkImmediately(queue.offerAll([1, 2]))
        _ = try await forkImmediately(queue.offer(3))
        _ = try await forkImmediately(queue.end)
        #expect(try await Effect.run(queue.take) == 1)
        #expect(try await Effect.run(queue.take) == 2)
        #expect(try await Effect.run(queue.take) == 3)
        let done = await runExit(queue.take)
        #expect(done.cause?.firstError != nil)
        #expect(done.hasDefects == false)
        #expect(try await Effect.run(queue.awaitTermination) == ())
        #expect(try await Effect.run(queue.offer(10)) == false)
    }

    @Test("done completes takes")
    func doneCompletesTakes() async throws {
        let queue = Queue<Int, Done<Void>>(capacity: 2)
        let taker = try await forkImmediately(queue.takeAll)
        #expect(taker.poll() == nil)
        #expect(queue.endSync())
        let exit = try await Effect.run(taker.awaitExit)
        #expect(exit.cause?.firstError != nil)
        #expect(exit.cause?.hasDefects == false)
    }

    @Test("end preserves Done for take and excludes it from await")
    func endPreservesDone() async throws {
        let queue = Queue<Never, Done<Void>>()
        let taker = try await forkImmediately(queue.take)
        let awaiter = try await forkImmediately(queue.awaitTermination)
        _ = try await Effect.run(queue.end)
        #expect(try await Effect.run(taker.awaitExit).cause?.firstError != nil)
        #expect(try await Effect.run(awaiter.join) == ())
    }

    @Test("fail drains buffered values before failing takers")
    func failDrainsBufferedValues() async throws {
        let queue = Queue<Int, TestError>(capacity: 2)
        _ = try await forkImmediately(queue.offerAll([1, 2, 3, 4]))
        _ = try await forkImmediately(queue.offer(5))
        _ = try await forkImmediately(queue.fail(TestError("boom")))
        #expect(try await Effect.run(queue.takeAll) == [1, 2])
        #expect(try await Effect.run(queue.takeAll) == [3, 4])
        #expect(try await Effect.run(queue.takeAll) == [5])
        let failure: Effect<[Int], TestError, NoRequirements> = queue.takeAll
        #expect(await runExit(failure).cause?.firstError == TestError("boom"))
        #expect(await runExit(queue.awaitTermination).cause?.firstError == TestError("boom"))
        #expect(try await Effect.run(queue.offer(6)) == false)
    }

    @Test("await preserves non-Done failures")
    func awaitPreservesFailures() async throws {
        let queue = Queue<Int, TestError>()
        let awaiter = try await forkImmediately(queue.awaitTermination)
        #expect(queue.failCauseSync(.failure(TestError("boom"))))
        #expect(try await Effect.run(awaiter.awaitExit).shape == #"Failure(Fail(TestError(boom)))"#)
    }

    @Test("takeN drains an insufficient batch after end")
    func takeNAfterEnd() async throws {
        let queue = Queue<Int, Done<Void>>()
        #expect(queue.offerAllSync([1, 2]) == [])
        #expect(queue.endSync())
        #expect(try await Effect.run(queue.take(min: 5, max: 5)) == [1, 2])
        #expect(await runExit(queue.take(min: 5, max: 5)).cause?.firstError != nil)
    }

    @Test("takeBetween drains a waiting batch on failure")
    func takeBetweenOnFailure() async throws {
        let queue = Queue<Int, TestError>()
        _ = try await Effect.run(queue.offerAll([1, 2]))
        let taker = try await forkImmediately(queue.take(min: 5, max: 8))
        #expect(taker.poll() == nil)
        _ = try await Effect.run(queue.fail(TestError("boom")))
        #expect(try await Effect.run(taker.join) == [1, 2])
        let exit = await runExit(queue.take(min: 5, max: 8))
        #expect(exit.cause?.firstError == TestError("boom"))
    }

    @Test("interrupt allows draining")
    func interruptAllowsDraining() async throws {
        let queue = Queue<Int, Never>(capacity: 10)
        _ = try await Effect.run(queue.offerAll([1, 2, 3, 4, 5]))
        #expect(try await Effect.run(queue.interrupt))
        #expect(try await Effect.run(queue.offer(6)) == false)
        #expect(try await Effect.run(queue.take(min: 5, max: 5)) == [1, 2, 3, 4, 5])
        #expect(await runExit(queue.take).hasInterrupts)
    }

    @Test("shutdownUnsafe returns true and preserves an existing failure")
    func shutdownPreservesFailure() async throws {
        let queue = Queue<Int, TestError>()
        #expect(queue.offerSync(1))
        #expect(queue.failCauseSync(.failure(TestError("boom"))))
        #expect(queue.shutdownSync())
        #expect(await runExit(queue.take).cause?.firstError == TestError("boom"))
    }

    @Test("offer dropping")
    func offerDropping() async throws {
        let queue = try await Effect.run(Queue<Int, Never>.make(capacity: 2, strategy: .dropping))
        #expect(queue.strategy == .dropping)
        #expect(try await Effect.run(queue.offerAll([1, 2, 3, 4])) == [3, 4])
        #expect(try await Effect.run(queue.offer(5)) == false)
        #expect(try await Effect.run(queue.takeAll) == [1, 2])
    }

    @Test("offer sliding")
    func offerSliding() async throws {
        let queue = try await Effect.run(Queue<Int, Never>.sliding(capacity: 2))
        #expect(queue.capacity == 2)
        #expect(try await Effect.run(queue.offerAll([1, 2, 3, 4])) == [])
        #expect(try await Effect.run(queue.offer(5)))
        #expect(try await Effect.run(queue.takeAll) == [4, 5])
    }

    @Test("poll returns Option for non-blocking take")
    func poll() async throws {
        let queue = Queue<Int?, Never>(capacity: 10)
        #expect(try await Effect.run(queue.poll) == Int??.none)
        #expect(queue.offerSync(nil))
        #expect(queue.offerSync(42))
        #expect(try await Effect.run(queue.poll) == Int??.some(nil))
        #expect(queue.pollSync() == Int??.some(42))
        #expect(queue.pollSync() == Int??.none)
    }

    @Test("peek views item without removing it")
    func peek() async throws {
        let queue = try await Effect.run(Queue<Int, Never>.bounded(capacity: 10))
        _ = try await Effect.run(queue.offer(42))
        #expect(try await Effect.run(queue.peek) == 42)
        #expect(try await Effect.run(queue.count) == 1)
        #expect(try await Effect.run(queue.peek) == 42)
        #expect(try await Effect.run(queue.take) == 42)
        #expect(queue.countSync() == 0)
        #expect(try await Effect.run(queue.isEmpty))
    }

    @Test("asEnqueue converts to write-only interface")
    func asEnqueue() async throws {
        let queue = try await Effect.run(Queue<Int, Never>.bounded(capacity: 10))
        let enqueue: any Enqueue<Int, Never> = queue
        #expect(try await Effect.run(enqueue.offer(1)))
        #expect(queue.pollSync() == 1)
    }

    @Test("asDequeue converts to read-only interface")
    func asDequeue() async throws {
        let queue = try await Effect.run(Queue<Int, Never>.unbounded())
        _ = try await Effect.run(queue.offer(42))
        let dequeue: any Dequeue<Int, Never> = queue
        #expect(try await Effect.run(dequeue.take) == 42)
    }

    @Test("failing with Done ends the queue normally")
    func failingWithDone() async throws {
        let queue = Queue<Int, Done<Void>>()
        #expect(queue.offerSync(1))
        #expect(try await Effect.run(queue.fail(.empty)))
        let cleared: Effect<[Int], Never, NoRequirements> = queue.clear
        #expect(try await Effect.run(cleared) == [1])
        #expect(try await Effect.run(queue.clear) == [])
        #expect(try await Effect.run(queue.awaitTermination) == ())
    }

    @Test("producers and consumers work through the Enqueue and Dequeue protocols")
    func protocols() async throws {
        func produce(_ queue: some Enqueue<Int, Done<Void>>) -> Effect<Bool, Never, NoRequirements>
        {
            queue.offerAll([1, 2]).andThen(queue.end)
        }
        func consume(_ queue: some Dequeue<Int, Done<Void>>) -> Effect<Void, Never, NoRequirements>
        {
            queue.awaitTermination
        }
        let queue = Queue<Int, Done<Void>>()
        #expect(try await Effect.run(produce(queue)))
        let awaiter = try await forkImmediately(consume(queue))
        #expect(try await Effect.run(queue.takeAll) == [1, 2])
        #expect(try await Effect.run(awaiter.join) == ())
    }

    /// Takes every item until the queue ends with `Done`.
    private func drain(_ queue: Queue<Int, Done<Void>>) async -> [Int] {
        var items: [Int] = []
        while case .success(let batch) = await runExit(queue.takeAll) {
            items += batch
        }
        return items
    }
}
