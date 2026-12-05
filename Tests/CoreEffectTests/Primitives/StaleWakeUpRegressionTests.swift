import CoreEffect
import Testing

/// When an operation that does not wait takes items woken takers were woken for, their
/// expectations shrink to the items left, so neither the room a queue without capacity offers
/// nor the next wake-up counts items that are gone.
@Suite("Stale wake-ups")
struct StaleWakeUpRegressionTests {
    @Test("a queue without capacity refuses an offer once a poll took a woken taker's item")
    func rendezvousRefusesOfferAfterPoll() async throws {
        let executor = ManualExecutor()
        let queue = Queue(capacity: 0)
        let taker = Effect.runFork(queue.take, executor: executor)
        executor.drain()
        #expect(queue.offerSync(1))
        #expect(queue.pollSync() as? Int == 1)
        #expect(queue.offerAllSync([2]) as? [Int] == [2])
        taker.interruptSync(as: nil)
        executor.drain()
        #expect(await taker.wasInterrupted)
        #expect(queue.countSync() == 0)
        #expect(queue.pollSync() == nil)
    }

    @Test(
        "a subscription wakes its next taker once take(upTo:) read a woken taker's message",
        .timeLimit(.minutes(1))
    )
    func subscriptionWakesNextTakerAfterTakeUpTo() async throws {
        let executor = ManualExecutor()
        let pubsub = PubSub(capacity: 4)
        let subscription = try await subscribe(pubsub)
        let first = Effect.runFork(subscription.take, executor: executor)
        executor.drain()
        #expect(pubsub.publishSync(1))
        #expect(try await ints(subscription.take(upTo: 1)) == [1])
        // The second taker waits on its own task while the first stays paused, so only a wake-up
        // the publish gives the second taker can complete it.
        let second = try await forkImmediately(subscription.take)
        #expect(pubsub.publishSync(2))
        #expect(await second.awaitExit().shape == "Success(2)")
        executor.drain()
        #expect(first.poll() == nil)
        first.interruptSync(as: nil)
        executor.drain()
    }
}
