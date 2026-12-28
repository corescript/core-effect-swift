import Effect
import Testing

/// Typed `PubSub` and `Subscription`, ported from Effect 4.1.7
/// `packages/effect/test/PubSub.test.ts`: the erased tests cover fan-out, strategies and
/// interruption; these cover what the types add, the message type and the scoped subscription.
@Suite("PubSub (typed)")
struct PubSubTests {
    @Test("sequential publishers and subscribers with one publisher and one subscriber")
    func onePublisherOneSubscriber() async throws {
        let values = Array(0..<10)
        let latch = Latch()
        let pubsub = try await Effect.run(PubSub<Int>.bounded(capacity: 10))
        let subscriber = try await forkImmediately(
            Effect.scoped(
                pubsub.subscribe().flatMap { subscription in
                    latch.wait.andThen(Effect.forEach(values) { _ in subscription.take })
                }
            )
        )
        #expect(try await Effect.run(pubsub.publishAll(values)))
        #expect(try await Effect.run(latch.open))
        #expect(try await Effect.run(subscriber.join) == values)
    }

    @Test("null values")
    func nullValues() async throws {
        let messages: [Int?] = [1, nil]
        let pubsub = try await Effect.run(PubSub<Int?>.unbounded())
        let taken: ScopedEffect<([Int?], [Int?]), Never, NoRequirements> = pubsub.subscribe()
            .zip(pubsub.subscribe())
            .flatMap { first, second in
                pubsub.publishAll(messages).andThen(first.takeAll.zip(second.takeAll))
            }
        let (first, second) = try await Effect.run(Effect.scoped(taken))
        #expect(first == messages)
        #expect(second == messages)
    }

    @Test("publish does not increase size while no subscribers")
    func publishWithoutSubscribers() async throws {
        let pubsub = try await Effect.run(PubSub<Int>.dropping(capacity: 2))
        #expect(try await Effect.run(pubsub.publish(1)))
        #expect(pubsub.publishSync(2))
        #expect(pubsub.countSync() == 0)
        #expect(pubsub.capacity == 2)
        #expect(pubsub.strategy == .dropping)
    }

    @Test("shutdown interrupts suspended subscribers")
    func shutdownInterruptsSubscribers() async throws {
        let pubsub = PubSub<Int>()
        let fiber = try await forkImmediately(
            Effect.scoped(pubsub.subscribe().flatMap { $0.take })
        )
        #expect(fiber.poll() == nil)
        _ = try await Effect.run(pubsub.shutdown)
        #expect(try await Effect.run(fiber.awaitExit).hasInterrupts)
        #expect(pubsub.isShutdown)
        #expect(try await Effect.run(pubsub.awaitShutdown) == ())
    }

    @Test("publish succeeds after interrupting a suspended subscriber")
    func publishAfterInterruptedSubscriber() async throws {
        let pubsub = try await Effect.run(PubSub<Int>.dropping(capacity: 1))
        let taken = pubsub.subscribe().flatMap { subscription in
            subscription.take.forkChild(options: ForkOptions(startsImmediately: true))
                .flatMap { fiber in fiber.interrupt }
                .andThen(pubsub.publish(42))
                .andThen(subscription.take.zip(subscription.count))
        }
        let (message, left) = try await Effect.run(Effect.scoped(taken))
        #expect(message == 42)
        #expect(left == 0)
    }

    @Test("publish returns false after shutdown")
    func publishAfterShutdown() async throws {
        let pubsub = try await Effect.run(PubSub<Int>.unbounded())
        _ = try await Effect.run(pubsub.shutdown)
        #expect(try await Effect.run(pubsub.publish(1)) == false)
        #expect(try await Effect.run(pubsub.publishAll([1, 2, 3])) == false)
    }

    @Test("poll and bounded takes succeed with typed messages without waiting")
    func pollAndTakeUpTo() async throws {
        let pubsub = PubSub<String>()
        let taken = pubsub.subscribe().flatMap { subscription in
            subscription.poll
                .zip(pubsub.publishAll(["a", "b", "c"]).andThen(subscription.take(upTo: 2)))
                .zip(subscription.take(min: 1, max: 5).zip(subscription.poll))
        }
        let ((empty, firstTwo), (rest, none)) = try await Effect.run(Effect.scoped(taken))
        #expect(empty == nil)
        #expect(firstTwo == ["a", "b"])
        #expect(rest == ["c"])
        #expect(none == nil)
    }
}
