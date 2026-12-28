import CoreEffect
import Testing

/// Waking a taker does not set items aside for it, as in Effect, where a woken taker retries its
/// take: an operation that does not wait still sees every buffered item, and a woken taker that
/// finds too few when it resumes waits again.
///
/// Each test pauses the woken taker on a ``ManualExecutor`` until the test drains it.
@Suite("Wake-up without ownership")
struct WakeUpRegressionTests {
    @Test("poll takes an item a woken taker has not taken yet", arguments: [false, true])
    func pollTakesWokenTakersItem(clears: Bool) async throws {
        let executor = ManualExecutor()
        let queue = Queue(capacity: 1)
        let taker = Effect.runFork(queue.take, executor: executor)
        executor.drain()
        #expect(queue.offerSync(1))
        #expect(queue.countSync() == 1)
        if clears {
            #expect(try await ints(queue.clear) == [1])
        } else {
            #expect(queue.pollSync() as? Int == 1)
        }
        #expect(queue.countSync() == 0)
        executor.drain()
        #expect(taker.poll() == nil)
        #expect(queue.offerSync(2))
        executor.drain()
        #expect(await taker.awaitExit().shape == "Success(2)")
    }

    @Test("take(upTo:) reads a message a subscription's woken taker has not read yet")
    func takeUpToReadsWokenTakersMessage() async throws {
        let executor = ManualExecutor()
        let pubsub = PubSub(capacity: 4)
        let subscription = try await subscribe(pubsub)
        let taker = Effect.runFork(subscription.take, executor: executor)
        executor.drain()
        #expect(pubsub.publishSync(1))
        #expect(try await ints(subscription.take(upTo: 1)) == [1])
        executor.drain()
        #expect(taker.poll() == nil)
        #expect(pubsub.publishSync(2))
        executor.drain()
        #expect(await taker.awaitExit().shape == "Success(2)")
    }
}
