import CoreEffect
import Testing

/// Ends of a waiting offer or publish that races with interruption.
///
/// Room for the offer can open after the fiber is interrupted but before its task has run the
/// wait's canceller, or the fiber can be interrupted after the room opened but before its task
/// resumes. Either way it must end as one coherent outcome, as in Effect, where neither can come
/// between the two: interrupted and not enqueued, or enqueued and succeeding. A
/// ``ManualExecutor`` holds the fiber's task still between the two events.
@Suite("Interrupted offers and publishes")
struct InterruptedOfferTests {
    @Test("an offer interrupted before room opens never enqueues its item")
    func interruptedOfferNeverEnqueues() async throws {
        let executor = ManualExecutor()
        let queue = Queue(capacity: 1)
        #expect(queue.offerSync(0))
        let offer = Effect.runFork(queue.offer(1), executor: executor)
        executor.drain()
        offer.interruptSync(as: nil)
        #expect(queue.pollSync() as? Int == 0)
        #expect(queue.pollSync() == nil)
        executor.drain()
        #expect(await offer.wasInterrupted)
        #expect(queue.countSync() == 0)
    }

    @Test("an offer that room opened for succeeds even if interrupted before it resumes")
    func admittedOfferSucceeds() async throws {
        let executor = ManualExecutor()
        let queue = Queue(capacity: 1)
        let confirmed = Ref(false)
        #expect(queue.offerSync(0))
        let offer = Effect.runFork(
            Effect.uninterruptibleMask { restore in
                restore(queue.offer(1)).flatMap { accepted in confirmed.set(accepted) }
            },
            executor: executor
        )
        executor.drain()
        #expect(queue.pollSync() as? Int == 0)
        offer.interruptSync(as: nil)
        executor.drain()
        _ = await offer.awaitExit()
        #expect(confirmed.getSync() as? Bool == true)
        #expect(queue.pollSync() as? Int == 1)
    }

    @Test("the unadmitted rest of an interrupted offerAll is withdrawn")
    func interruptedOfferAllKeepsWhatWasAdmitted() async throws {
        let executor = ManualExecutor()
        let queue = Queue(capacity: 1)
        let offer = Effect.runFork(queue.offerAll([1, 2, 3]), executor: executor)
        executor.drain()
        #expect(queue.pollSync() as? Int == 1)
        offer.interruptSync(as: nil)
        #expect(queue.pollSync() as? Int == 2)
        #expect(queue.pollSync() == nil)
        executor.drain()
        #expect(await offer.wasInterrupted)
    }

    @Test("a publish interrupted before room opens is never delivered")
    func interruptedPublishNeverDelivered() async throws {
        let executor = ManualExecutor()
        let pubsub = PubSub(capacity: 1)
        let subscription = try await subscribe(pubsub)
        #expect(pubsub.publishSync(0))
        let publish = Effect.runFork(pubsub.publish(1), executor: executor)
        executor.drain()
        publish.interruptSync(as: nil)
        #expect(try await ints(subscription.take(upTo: 2)) == [0])
        executor.drain()
        #expect(await publish.wasInterrupted)
        #expect(try await ints(subscription.take(upTo: 2)).isEmpty)
    }

    @Test("a publish that room opened for succeeds even if interrupted before it resumes")
    func admittedPublishSucceeds() async throws {
        let executor = ManualExecutor()
        let pubsub = PubSub(capacity: 1)
        let subscription = try await subscribe(pubsub)
        #expect(pubsub.publishSync(0))
        let publish = Effect.runFork(pubsub.publish(1), executor: executor)
        executor.drain()
        #expect(try await ints(subscription.take(upTo: 1)) == [0])
        publish.interruptSync(as: nil)
        executor.drain()
        #expect(try await value(publish.join, as: Bool.self))
        #expect(try await ints(subscription.take(upTo: 2)) == [1])
    }
}
