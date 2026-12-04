import Effect
import Testing

/// A failure a consumer's producer ends a queue with.
private struct ProducerError: Error, Equatable {
    let reason: String
}

// The typed concurrency primitives, used as a dependent package uses them: through
// `import Effect` alone.
@Suite("Effect primitives as a dependency")
struct PrimitivesTests {
    @Test("A queue that ends normally hands its items over, then fails takers with Done")
    func queueEndsWithDone() async throws {
        let queue = try await Effect.run(Queue<String, Done<Void>>.bounded(capacity: 2))
        let produce: any Enqueue<String, Done<Void>> = queue
        let consume: any Dequeue<String, Done<Void>> = queue

        #expect(try await Effect.run(produce.offerAll(["a", "b"]).andThen(produce.end)))
        #expect(try await Effect.run(consume.takeAll) == ["a", "b"])
        let afterEnd = await Effect.runExit(consume.take)
        #expect(afterEnd.cause?.firstError != nil)
        let terminated: Effect<Void, Never, NoRequirements> = consume.awaitTermination
        try await Effect.run(terminated)
    }

    @Test("A queue that fails hands its typed failure to takers after draining")
    func queueFailsWithTypedError() async throws {
        let queue = Queue<Int, ProducerError>()
        #expect(queue.offerSync(1))
        #expect(try await Effect.run(queue.fail(ProducerError(reason: "disk full"))))
        #expect(try await Effect.run(queue.take) == 1)
        await #expect(throws: ProducerError(reason: "disk full")) {
            try await Effect.run(queue.take)
        }
    }

    @Test("A subscription receives what is published while its scope is open")
    func pubSubSubscription() async throws {
        let pubsub = PubSub<Int>()
        let received = pubsub.subscribe().flatMap { subscription in
            pubsub.publishAll([1, 2, 3]).andThen(subscription.take(min: 3, max: 3))
        }
        #expect(try await Effect.run(Effect.scoped(received)) == [1, 2, 3])
        #expect(pubsub.publishSync(4))
        #expect(pubsub.countSync() == 0)
    }

    @Test("Semaphore, Latch and SynchronizedRef guard effects without changing their types")
    func guards() async throws {
        let semaphore = Semaphore(permits: 1)
        let latch = Latch(isOpen: true)
        let ref = SynchronizedRef(1)
        let update: Effect<Int, ProducerError, NoRequirements> = ref.updateAndGet(effect: {
            Effect.succeed($0 + 1)
        })
        let guarded = semaphore.withPermit(latch.whenOpen(update))
        #expect(try await Effect.run(guarded) == 2)
        #expect(ref.getSync() == 2)
    }
}
