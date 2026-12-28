import CoreEffect
import Testing

/// Gate 4: publishers and subscribers contend on one pubsub across threads while subscribers and
/// a publisher are interrupted; every subscriber must receive every published message once, all
/// in the same order.
@Suite("Stress: PubSub", .timeLimit(.minutes(1)))
struct PubSubStressTests {
    @Test("a pubsub delivers every message once, in one order, despite interruptions")
    func deliversEveryMessageOnce() async throws {
        let messagesEach = 1000
        let pubsub = PubSub(capacity: 4)
        let subscriptions = try await (0..<4).asyncMap { _ in try await subscribe(pubsub) }
        let logs = subscriptions.map { _ in Recorded() }
        var consumers = zip(subscriptions, logs).map { Effect.runFork(subscriber($0, $1)) }
        let published = Recorded()
        let publishers = (0..<4).map { publisher in
            let messages = Array(publisher * messagesEach..<(publisher + 1) * messagesEach)
            return Effect.runFork(
                .forEachDiscarding(messages) { message, _ in
                    publishAndRecord(pubsub, message, published)
                }
            )
        }
        var shuffle = Shuffle(seed: 31)
        for round in 0..<200 {
            let index = shuffle.below(consumers.count)
            consumers[index].interruptSync(as: nil)
            _ = await consumers[index].awaitExit()
            consumers[index] = Effect.runFork(subscriber(subscriptions[index], logs[index]))
            if round == 20 { publishers[0].interruptSync(as: nil) }
            await Task.yield()
        }
        _ = await exits(of: publishers)
        for consumer in consumers { consumer.interruptSync(as: nil) }
        _ = await exits(of: consumers)

        let expected = distinct(published.values)
        #expect(Set(messagesEach..<4 * messagesEach).isSubset(of: expected))
        var first: [Int]?
        for (subscription, log) in zip(subscriptions, logs) {
            let received = log.values + (try await ints(subscription.take(upTo: .max)))
            #expect(distinct(received) == expected, "a message was lost or invented")
            if let first {
                #expect(received == first, "subscribers saw different orders")
            } else {
                first = received
            }
        }
    }
}

/// Takes from `subscription` until interrupted, recording each message even if the fiber is
/// interrupted as it arrives.
private func subscriber(_ subscription: PubSub.Subscription, _ log: Recorded) -> Effect {
    loop(
        .uninterruptibleMask { restore in
            restore(subscription.take).flatMap { message in log.record(message).as(true) }
        }
    )
}

/// Publishes `message` and records it if it was published, even if the fiber is interrupted as
/// it is.
private func publishAndRecord(_ pubsub: PubSub, _ message: Any, _ published: Recorded) -> Effect {
    let message = Box(message)
    return .uninterruptibleMask { restore in
        restore(pubsub.publish(message.value)).flatMap(as: Bool.self) { accepted in
            accepted ? published.record(message.value) : .void
        }
    }
}
