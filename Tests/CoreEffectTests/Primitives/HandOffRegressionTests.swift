import CoreEffect
import Testing

/// Items and messages a queue or subscription hands to a woken taker before it resumes stay in
/// the buffer, in order, until that taker takes them in its own step, as in Effect, where a woken
/// taker retries the take: an interrupted taker never reorders them, sliding still keeps the
/// newest item, and a shutdown still fails the taker.
///
/// Each test suspends takers on a ``ManualExecutor`` so that it acts between the wake-up and the
/// taker's resumption.
@Suite("Hand-off to woken takers")
struct HandOffRegressionTests {
    @Test("an interrupted woken taker does not reorder a queue's items")
    func queueOrderSurvivesInterruptedTaker() async throws {
        let executor = ManualExecutor()
        let queue = Queue()
        let first = Effect.runFork(queue.take, executor: executor)
        let second = Effect.runFork(queue.take, executor: executor)
        executor.drain()
        _ = queue.offerAllSync([1, 2])
        first.interruptSync(as: nil)
        executor.drain()
        #expect(await first.wasInterrupted)
        #expect(await second.awaitExit().shape == "Success(1)")
        #expect(try await value(queue.take, as: Int.self) == 2)
    }

    @Test("an interrupted woken taker does not reorder a subscription's messages")
    func subscriptionOrderSurvivesInterruptedTaker() async throws {
        let executor = ManualExecutor()
        let pubsub = PubSub(capacity: 4)
        let subscription = try await subscribe(pubsub)
        let first = Effect.runFork(subscription.take, executor: executor)
        let second = Effect.runFork(subscription.take, executor: executor)
        executor.drain()
        #expect(try await value(pubsub.publishAll([1, 2]), as: Bool.self))
        first.interruptSync(as: nil)
        executor.drain()
        #expect(await first.wasInterrupted)
        #expect(await second.awaitExit().shape == "Success(1)")
        #expect(try await value(subscription.take, as: Int.self) == 2)
    }

    @Test("a sliding queue keeps the newest item offered before a woken taker resumes")
    func slidingKeepsNewestItem() async throws {
        let executor = ManualExecutor()
        let queue = Queue(capacity: 1, strategy: .sliding)
        let taker = Effect.runFork(queue.take, executor: executor)
        executor.drain()
        #expect(queue.offerSync(1))
        #expect(queue.offerSync(2))
        executor.drain()
        #expect(await taker.awaitExit().shape == "Success(2)")
        #expect(queue.countSync() == 0)
    }

    @Test("shutting a queue down fails a woken taker that has not resumed")
    func queueShutdownFailsWokenTaker() async throws {
        let executor = ManualExecutor()
        let queue = Queue()
        let taker = Effect.runFork(queue.take, executor: executor)
        executor.drain()
        #expect(queue.offerSync(1))
        #expect(queue.shutdownSync())
        executor.drain()
        #expect(await taker.wasInterrupted)
    }

    @Test("shutting a pubsub down fails a woken taker that has not resumed")
    func pubsubShutdownFailsWokenTaker() async throws {
        let executor = ManualExecutor()
        let pubsub = PubSub(capacity: 4)
        let subscription = try await subscribe(pubsub)
        let taker = Effect.runFork(subscription.take, executor: executor)
        executor.drain()
        #expect(pubsub.publishSync(1))
        _ = try await run(pubsub.shutdown)
        executor.drain()
        #expect(await taker.wasInterrupted)
    }
}
