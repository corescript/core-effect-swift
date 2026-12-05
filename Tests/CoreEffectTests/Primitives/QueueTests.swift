import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Queue.test.ts`: offering, taking and the three
/// strategies.
@Suite("Queue")
struct QueueTests {
    @Test("offerAll does not park beside available capacity")
    func offerAllDoesNotPark() async throws {
        let queue = Queue(capacity: 1)
        #expect(queue.offerSync(0))
        let fiber = try await forkImmediately(queue.offerAll([1]))
        #expect(fiber.poll() == nil)
        #expect(try await value(queue.take, as: Int.self) == 0)
        #expect(try await value(fiber.join, as: [Any].self).isEmpty)
    }

    @Test("isFull is true exactly when the buffer holds capacity items")
    func isFull() async throws {
        let queue = Queue(capacity: 2)
        #expect(try await value(queue.isFull, as: Bool.self) == false)
        #expect(queue.offerSync(1))
        #expect(try await value(queue.isFull, as: Bool.self) == false)
        #expect(queue.offerSync(2))
        #expect(try await value(queue.isFull, as: Bool.self))
        #expect(try await value(queue.take, as: Int.self) == 1)
        #expect(try await value(queue.isFull, as: Bool.self) == false)
        let unbounded = Queue()
        #expect(unbounded.offerSync(1))
        #expect(try await value(unbounded.isFull, as: Bool.self) == false)
    }

    @Test("zero-capacity offer and take can rendezvous")
    func zeroCapacityRendezvous() async throws {
        let queue = Queue(capacity: 0)
        let offerer = try await forkImmediately(queue.offer(1))
        let taker = try await forkImmediately(queue.take)
        #expect(try await value(offerer.join, as: Bool.self))
        #expect(try await value(taker.join, as: Int.self) == 1)
    }

    @Test("bounded offerAll waits until capacity is released")
    func boundedOfferAllWaits() async throws {
        let queue = Queue(capacity: 2)
        let fiber = try await forkImmediately(queue.offerAll([1, 2, 3, 4]))
        #expect(fiber.poll() == nil)
        #expect(try await ints(queue.takeAll) == [1, 2])
        #expect(try await value(fiber.join, as: [Any].self).isEmpty)
        #expect(try await ints(queue.takeAll) == [3, 4])
    }

    @Test("one take effect takes a message each time it runs, waiting while the queue is empty")
    func oneTakeEffectRunsRepeatedly() async throws {
        let queue = Queue(capacity: 2)
        let take = queue.take
        #expect(queue.offerSync(1))
        #expect(try await value(take, as: Int.self) == 1)
        let waiting = try await forkImmediately(take)
        #expect(waiting.poll() == nil)
        #expect(queue.offerSync(2))
        #expect(try await value(waiting.join, as: Int.self) == 2)
        _ = try await run(queue.end)
        #expect(await runExit(take).cause?.firstError is Cause.Done)
    }

    @Test("an offer to a bounded queue waits only while the queue is open and full")
    func offerWaitsOnlyWhileOpenAndFull() async throws {
        let queue = Queue(capacity: 1)
        let offer = queue.offer(1)
        #expect(try await value(offer, as: Bool.self))
        let blocked = try await forkImmediately(offer)
        #expect(blocked.poll() == nil)
        #expect(try await value(queue.take, as: Int.self) == 1)
        #expect(try await value(blocked.join, as: Bool.self))
        _ = try await run(queue.end)
        #expect(try await !value(offer, as: Bool.self))
        #expect(try await value(queue.take, as: Int.self) == 1)
        #expect(try await !value(offer, as: Bool.self))
    }

    @Test("resuming a blocked producer does not enqueue its message twice")
    func resumedProducerEnqueuesOnce() async throws {
        let queue = Queue(capacity: 1)
        #expect(queue.offerSync(0))
        let producer = try await forkImmediately(queue.offer(1).andThen(queue.take))
        #expect(try await value(queue.take, as: Int.self) == 0)
        #expect(try await value(producer.join, as: Int.self) == 1)
        #expect(try await value(queue.clear, as: [Any].self).isEmpty)
    }

    @Test(
        "zero-capacity take reserves the message before resuming offer",
        arguments: [false, true],
        [TakeKind.take, .takeAll, .clear]
    )
    func zeroCapacityTakeReserves(batchOffer: Bool, take: TakeKind) async throws {
        let queue = Queue(capacity: 0)
        let offer = batchOffer ? queue.offerAll([1]) : queue.offer(1)
        let producer = try await forkImmediately(offer.andThen(queue.take))
        #expect(try await ints(take.effect(on: queue)) == [1])
        #expect(producer.poll() == nil)
        _ = queue.shutdownSync()
        #expect(await producer.awaitExit().hasInterrupts)
    }

    @Test(
        "resuming offer can shut down the queue with another blocked producer",
        arguments: [false, true]
    )
    func resumedOfferShutsDown(batchOffer: Bool) async throws {
        let queue = Queue(capacity: 1)
        #expect(queue.offerSync(0))
        let offer = batchOffer ? queue.offerAll([1]) : queue.offer(1)
        let producer = try await forkImmediately(offer.andThen(queue.shutdown))
        let pending = try await forkImmediately(queue.offer(2))
        #expect(producer.poll() == nil)
        #expect(pending.poll() == nil)
        #expect(try await value(queue.take, as: Int.self) == 0)
        _ = try await run(producer.join)
        #expect(try await !value(pending.join, as: Bool.self))
    }

    @Test(
        "resuming offer does not overfill the queue with reentrant offers",
        arguments: [false, true]
    )
    func resumedOfferDoesNotOverfill(batchOffer: Bool) async throws {
        let queue = Queue(capacity: 2)
        _ = queue.offerAllSync([0, 1])
        let offer = batchOffer ? queue.offerAll([2]) : queue.offer(2)
        let producer = try await forkImmediately(offer.andThen(queue.offer(3)))
        _ = try await forkImmediately(queue.offer(4))
        #expect(try await ints(queue.takeAll) == [0, 1])
        #expect(queue.countSync() <= 2)
        _ = queue.shutdownSync()
        _ = await producer.awaitExit()
    }

    @Test("takeN")
    func takeN() async throws {
        let queue = Queue()
        _ = try await forkImmediately(queue.offerAll([1, 2, 3, 4]))
        #expect(try await ints(queue.take(min: 2, max: 2)) == [1, 2])
        #expect(try await ints(queue.take(min: 2, max: 2)) == [3, 4])
    }

    @Test("takeN on a partial batch does not wake its taker")
    func takeNPartialBatchWaits() async throws {
        let queue = Queue()
        let taker = try await forkImmediately(queue.take(min: 2, max: 2))
        #expect(queue.offerSync(1))
        #expect(taker.poll() == nil)
        #expect(queue.offerSync(2))
        #expect(try await ints(taker.join) == [1, 2])
    }

    @Test("takeN with max below min waits for min items, then takes max of them")
    func takeNMaxBelowMin() async throws {
        let queue = Queue()
        let taker = try await forkImmediately(queue.take(min: 3, max: 1))
        #expect(queue.offerSync(1))
        #expect(queue.offerSync(2))
        #expect(taker.poll() == nil)
        #expect(queue.offerSync(3))
        #expect(try await ints(taker.join) == [1])
        #expect(queue.countSync() == 2)
    }

    @Test(
        "receiving does not miss an offer during the check-to-registration yield",
        arguments: [TakeKind.take, .takeN, .takeAll, .takeBetween, .peek]
    )
    func receiverDoesNotMissOffer(receive: TakeKind) async throws {
        let queue = Queue()
        let padded = (0..<5).reduce(Effect.void) { effect, _ in effect.andThen(.void) }
            .andThen(receive.effect(on: queue))
            .locally(References.maxOpsBeforeYield, 8)
        let taker = try await run(padded.forkDetached()) as! Fiber
        let offerer = try await run(queue.offer(1).forkDetached()) as! Fiber
        #expect(try await value(offerer.join, as: Bool.self))
        #expect(try await ints(taker.join) == [1])
        #expect(queue.countSync() == (receive == .peek ? 1 : 0))
    }

    @Test("takeN and takeBetween keep waiting on a partial batch")
    func partialBatchKeepsWaiting() async throws {
        let first = Queue()
        #expect(first.offerSync(1))
        let takeN = try await forkImmediately(first.take(min: 3, max: 3))
        let second = Queue()
        #expect(second.offerSync(1))
        let takeBetween = try await forkImmediately(second.take(min: 2, max: 5))
        #expect(takeN.poll() == nil)
        #expect(takeBetween.poll() == nil)
        _ = first.offerAllSync([2, 3])
        _ = second.offerAllSync([2, 3])
        #expect(try await ints(takeN.join) == [1, 2, 3])
        #expect(try await ints(takeBetween.join) == [1, 2, 3])
    }

    @Test("takeN ending at an offerAll boundary keeps the next message")
    func takeNKeepsNextMessage() async throws {
        let queue = Queue()
        _ = queue.offerAllSync([1, 2])
        _ = queue.offerAllSync([3])
        #expect(try await ints(queue.take(min: 2, max: 2)) == [1, 2])
        #expect(queue.countSync() == 1)
        #expect(try await value(queue.peek, as: Int.self) == 3)
        #expect(try await value(queue.take, as: Int.self) == 3)
        #expect(queue.offerSync(99))
        #expect(try await value(queue.take, as: Int.self) == 99)
        #expect(queue.countSync() == 0)
    }

    @Test("takeN and takeBetween normalize element counts before waiting")
    func nonPositiveCountsTakeNothing() async throws {
        let queue = Queue()
        #expect(queue.offerSync(1))
        #expect(try await ints(queue.take(min: 0, max: 0)).isEmpty)
        #expect(try await ints(queue.take(min: -1, max: 2)).isEmpty)
        #expect(try await ints(queue.takeAll) == [1])
    }

    @Test("take can be interrupted without losing offers")
    func interruptedTakeLosesNothing() async throws {
        let queue = Queue()
        let interrupted = try await forkImmediately(queue.take)
        #expect(try await value(interrupted.interrupt, as: Exit.self).hasInterrupts)
        let live = try await forkImmediately(queue.take)
        #expect(queue.offerSync(1))
        #expect(try await value(live.join, as: Int.self) == 1)
    }

    @Test("offerAll can be interrupted")
    func offerAllInterrupted() async throws {
        let queue = Queue(capacity: 2)
        let fiber = try await forkImmediately(queue.offerAll([1, 2, 3, 4]))
        _ = try await run(fiber.interrupt)
        #expect(try await ints(queue.takeAll) == [1, 2])
        #expect(queue.offerSync(5))
        #expect(try await ints(queue.takeAll) == [5])
    }

    @Test("poll returns Option for non-blocking take")
    func poll() async throws {
        let queue = Queue(capacity: 10)
        #expect(unwrapped(try await run(queue.poll)) == nil)
        #expect(queue.offerSync(42))
        #expect(queue.pollSync() as? Int == 42)
        #expect(queue.pollSync() == nil)
    }

    @Test("peek views item without removing it")
    func peek() async throws {
        let queue = Queue(capacity: 10)
        #expect(queue.offerSync(42))
        #expect(try await value(queue.peek, as: Int.self) == 42)
        #expect(queue.countSync() == 1)
        #expect(try await value(queue.peek, as: Int.self) == 42)
        #expect(try await value(queue.take, as: Int.self) == 42)
        #expect(queue.countSync() == 0)
    }
}

/// The ways of receiving from a queue that tests run alike.
enum TakeKind: Sendable, CaseIterable {
    case take, takeN, takeAll, takeBetween, clear, peek

    /// An effect receiving from `queue` that succeeds with an array of items.
    func effect(on queue: Queue) -> Effect {
        switch self {
        case .take: queue.take.map { [$0] }
        case .takeN: queue.take(min: 1, max: 1)
        case .takeAll: queue.takeAll
        case .takeBetween: queue.take(min: 1, max: 5)
        case .clear: queue.clear
        case .peek: queue.peek.map { [$0] }
        }
    }
}
