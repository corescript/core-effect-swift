import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/PubSub.test.ts`: publishing, subscribing and
/// shutting down.
@Suite("PubSub")
struct PubSubTests {
    @Test("takeBetween returns a large backlog")
    func largeBacklog() async throws {
        let values = Array(0..<200_000)
        let pubsub = PubSub()
        let subscription = try await subscribe(pubsub)
        #expect(try await value(pubsub.publishAll(values), as: Bool.self))
        #expect(try await ints(subscription.take(min: 1, max: values.count)) == values)
    }

    @Test("takeBetween with max below min takes nothing at once")
    func takeBetweenMaxBelowMin() async throws {
        let pubsub = PubSub()
        let subscription = try await subscribe(pubsub)
        #expect(try await value(pubsub.publishAll([1, 2, 3]), as: Bool.self))
        #expect(try await ints(subscription.take(min: 2, max: 1)).isEmpty)
        #expect(try await ints(subscription.takeAll) == [1, 2, 3])
    }

    @Test(
        "sliding capacity delivers each retained message once per subscriber",
        arguments: [false, true],
        [1, 2, 3]
    )
    func slidingDeliversRetainedOnce(batch: Bool, capacity: Int) async throws {
        let pubsub = PubSub(capacity: capacity, strategy: .sliding)
        let first = try await subscribe(pubsub)
        let second = try await subscribe(pubsub)
        let values = Array(1...capacity + 2)
        let retained = Array(values.suffix(capacity))
        _ = try await run(pubsub.publishAll(values))
        let received =
            batch
            ? try await ints(first.takeAll)
            : try await ints(.forEach(retained) { _, _ in first.take })
        #expect(received == retained)
        #expect(try await ints(first.take(upTo: capacity)).isEmpty)
        #expect(try await ints(second.take(upTo: capacity)) == retained)
    }

    @Test(
        "unsubscribing after a slide preserves the other subscriber's messages",
        arguments: [1, 2, 3]
    )
    func unsubscribeAfterSlide(capacity: Int) async throws {
        let pubsub = PubSub(capacity: capacity, strategy: .sliding)
        let scope = Scope()
        let first = try await subscribe(pubsub, in: scope)
        let second = try await subscribe(pubsub)
        let values = Array(1...capacity + 2)
        _ = try await run(pubsub.publishAll(values))
        _ = try await run(first.takeAll)
        _ = try await run(scope.close(.void))
        #expect(try await ints(second.take(upTo: capacity)) == Array(values.suffix(capacity)))
    }

    @Test("publishAll - capacity N (BoundedPubSubPow2 / BoundedPubSubArb)", arguments: [2, 4, 3])
    func publishAllToBoundedPubSub(capacity: Int) async throws {
        let pubsub = PubSub(capacity: capacity)
        let first = try await subscribe(pubsub)
        let second = try await subscribe(pubsub)
        _ = try await run(pubsub.publishAll([1, 2]))
        #expect(try await ints(first.takeAll) == [1, 2])
        #expect(try await ints(second.takeAll) == [1, 2])
    }

    @Test("sequential publishers and subscribers with one publisher and one subscriber")
    func sequentialOneToOne() async throws {
        let values = Array(0...9)
        let latch = Latch()
        let pubsub = PubSub(capacity: 10)
        let subscriber = try await forkImmediately(
            Effect.scoped(
                pubsub.subscribe().flatMap(as: PubSub.Subscription.self) { subscription in
                    latch.wait.andThen(.forEach(values) { _, _ in subscription.take })
                }
            )
        )
        _ = try await run(pubsub.publishAll(values))
        _ = try await run(latch.open)
        #expect(try await ints(subscriber.join) == values)
    }

    @Test("sequential publishers and subscribers with one publisher and two subscribers")
    func sequentialOneToTwo() async throws {
        let values = Array(0...9)
        let latch = Latch()
        let pubsub = PubSub(capacity: 10)
        let subscribers = try await (0..<2).asyncMap { _ in
            try await forkImmediately(
                Effect.scoped(
                    pubsub.subscribe().flatMap(as: PubSub.Subscription.self) { subscription in
                        latch.wait.andThen(.forEach(values) { _, _ in subscription.take })
                    }
                )
            )
        }
        _ = try await run(pubsub.publishAll(values))
        _ = try await run(latch.open)
        for subscriber in subscribers { #expect(try await ints(subscriber.join) == values) }
    }

    @Test("null values")
    func nullValues() async throws {
        let pubsub = PubSub()
        let first = try await subscribe(pubsub)
        let second = try await subscribe(pubsub)
        _ = try await run(pubsub.publishAll([1, Int?.none as Any]))
        for subscription in [first, second] {
            let taken = try await value(subscription.takeAll, as: [Any].self)
            #expect(taken.count == 2)
            #expect(taken[0] as? Int == 1)
            #expect(unwrapped(taken[1]) == nil)
        }
    }

    @Test("publish does not increase size while no subscribers")
    func publishWithoutSubscribers() async throws {
        let pubsub = PubSub(capacity: 2, strategy: .dropping)
        #expect(try await value(pubsub.publish(1), as: Bool.self))
        #expect(try await value(pubsub.publish(2), as: Bool.self))
        #expect(pubsub.countSync() == 0)
    }

    @Test("publishAll does not increase size while no subscribers")
    func publishAllWithoutSubscribers() async throws {
        let pubsub = PubSub(capacity: 2, strategy: .dropping)
        #expect(try await value(pubsub.publishAll([1, 2]), as: Bool.self))
        #expect(pubsub.countSync() == 0)
    }

    @Test("shutdown interrupts suspended subscribers")
    func shutdownInterruptsTake() async throws {
        let pubsub = PubSub()
        let subscription = try await subscribe(pubsub)
        let fiber = try await forkImmediately(subscription.take)
        _ = try await run(pubsub.shutdown)
        #expect(await fiber.wasInterrupted)
        #expect(await runExit(subscription.take).hasInterrupts)
        _ = try await run(pubsub.awaitShutdown)
    }

    @Test("shutdown interrupts suspended takeAll subscribers")
    func shutdownInterruptsTakeAll() async throws {
        let pubsub = PubSub()
        let subscription = try await subscribe(pubsub)
        let fiber = try await forkImmediately(subscription.takeAll)
        _ = try await run(pubsub.shutdown)
        #expect(await fiber.wasInterrupted)
    }

    @Test("publish succeeds after interrupting a suspended subscriber")
    func publishAfterInterruptedTake() async throws {
        let pubsub = PubSub(capacity: 1, strategy: .dropping)
        let subscription = try await subscribe(pubsub)
        let fiber = try await forkImmediately(subscription.take)
        _ = try await run(fiber.interrupt)
        #expect(try await value(pubsub.publish(42), as: Bool.self))
        #expect(try await value(subscription.take, as: Int.self) == 42)
    }

    @Test("an interrupted take never swallows the next message")
    func interruptedTakeKeepsMessage() async throws {
        let pubsub = PubSub(capacity: 4)
        let subscription = try await subscribe(pubsub)
        let fiber = try await forkImmediately(subscription.take)
        _ = try await run(fiber.interrupt)
        _ = try await run(pubsub.publish(1))
        #expect(try await ints(subscription.take(upTo: 1)) == [1])
    }

    @Test("a message handed to an interrupted take goes back to its subscription")
    func handedMessageGoesBack() async throws {
        let executor = ManualExecutor()
        let pubsub = PubSub(capacity: 4)
        let subscription = try await subscribe(pubsub)
        let taker = Effect.runFork(subscription.take, executor: executor)
        executor.drain()
        #expect(pubsub.publishSync(1))
        taker.interruptSync(as: nil)
        executor.drain()
        #expect(await taker.wasInterrupted)
        #expect(try await value(subscription.count, as: Int.self) == 1)
        #expect(try await value(subscription.take, as: Int.self) == 1)
    }

    @Test("a take that starts waiting after unsubscribe is interrupted")
    func takeAfterUnsubscribe() async throws {
        let pubsub = PubSub()
        let scope = Scope()
        let subscription = try await subscribe(pubsub, in: scope)
        let fiber = try await forkImmediately(subscription.take)
        _ = try await run(scope.close(.void))
        #expect(await fiber.wasInterrupted)
        #expect(await runExit(subscription.take).hasInterrupts)
    }

    @Test("an interrupted backpressured publisher never publishes later")
    func interruptedPublisher() async throws {
        let pubsub = PubSub(capacity: 1)
        let subscription = try await subscribe(pubsub)
        _ = try await run(pubsub.publish(1))
        let fiber = try await forkImmediately(pubsub.publish(2))
        _ = try await run(fiber.interrupt)
        #expect(try await ints(subscription.take(upTo: 1)) == [1])
        #expect(try await ints(subscription.take(upTo: 1)).isEmpty)
    }

    @Test("publish returns false after shutdown")
    func publishAfterShutdown() async throws {
        let pubsub = PubSub()
        _ = try await run(pubsub.shutdown)
        #expect(try await !value(pubsub.publish(1), as: Bool.self))
        #expect(pubsub.isShutdown)
    }

    @Test("publishAll returns false after shutdown")
    func publishAllAfterShutdown() async throws {
        let pubsub = PubSub()
        _ = try await run(pubsub.shutdown)
        #expect(try await !value(pubsub.publishAll([1, 2, 3]), as: Bool.self))
    }

    @Test("poll takes a message without waiting")
    func poll() async throws {
        let pubsub = PubSub()
        let subscription = try await subscribe(pubsub)
        #expect(unwrapped(try await run(subscription.poll)) == nil)
        _ = try await run(pubsub.publish(7))
        #expect(unwrapped(try await run(subscription.poll)) as? Int == 7)
    }
}

/// Subscribes to `pubsub` in `scope`, which the test never closes unless it passes one.
func subscribe(_ pubsub: PubSub, in scope: Scope = Scope()) async throws -> PubSub.Subscription {
    try await value(
        pubsub.subscribe().providingService(Scope.id, scope),
        as: PubSub.Subscription.self
    )
}
