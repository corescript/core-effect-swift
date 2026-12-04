import CoreEffect
import Testing

/// Gate 4: many fibers contend on one queue across threads while others are interrupted
/// mid-wait; no item may be lost, duplicated or invented, and every waiter must end.
@Suite("Stress: Queue", .timeLimit(.minutes(1)))
struct QueueStressTests {
    @Test("a queue conserves items under contention and interruption")
    func conservesItems() async throws {
        let (producerCount, itemsEach) = (8, 1000)
        let produced = producerCount * itemsEach
        let queue = Queue(capacity: 4)
        let (confirmed, received) = (Recorded(), Recorded())
        let producers = (0..<producerCount).map { producer in
            let items = Array(producer * itemsEach..<(producer + 1) * itemsEach)
            return Effect.runFork(
                .forEachDiscarding(items) { item, _ in offerAndRecord(queue, item, confirmed) }
            )
        }
        let consumers = (0..<6).map { _ in Effect.runFork(loop(takeAndRecord(queue, received))) }
        var shuffle = Shuffle(seed: 23)
        var chaos: [Fiber] = []
        for round in 0..<1000 {
            let fiber = Effect.runFork(
                round.isMultiple(of: 2)
                    ? takeAndRecord(queue, received)
                    : offerAndRecord(queue, produced + round, confirmed)
            )
            if shuffle.below(4) != 0 { fiber.interruptSync(as: nil) }
            if round == 100 {
                producers[0].interruptSync(as: nil)
                consumers[0].interruptSync(as: nil)
            }
            chaos.append(fiber)
            await Task.yield()
        }
        _ = await exits(of: producers)
        #expect(queue.endSync())
        _ = await exits(of: consumers + chaos)

        let leftover = try await ints(queue.clear)
        let delivered = distinct(received.values + leftover)
        #expect(delivered == distinct(confirmed.values), "an item was lost or invented")
        #expect(Set(itemsEach..<produced).isSubset(of: delivered))
    }

    @Test("consumers interrupted while they take lose and duplicate nothing")
    func interruptedConsumersLoseNothing() async throws {
        let itemCount = 20_000
        let queue = Queue(capacity: 16)
        let received = Recorded()
        let producers = (0..<4).map { producer in
            Effect.runFork(
                .forEachDiscarding(Array(stride(from: producer, to: itemCount, by: 4))) { item, _ in
                    queue.offer(item)
                }
            )
        }
        let consumers = await withTaskGroup(of: [Fiber].self) { group in
            for seed in 1...4 {
                group.addTask { await interruptionStorm(queue, received, seed: UInt64(seed)) }
            }
            return await group.reduce(into: []) { $0 += $1 }
        }
        _ = await exits(of: producers)
        #expect(queue.endSync())
        _ = await exits(of: consumers)

        let leftover = try await ints(queue.clear)
        #expect(distinct(received.values + leftover) == Set(0..<itemCount))
    }

    @Test("an offer interrupted while the queue makes room never enqueues its item")
    func interruptedOffersNeverEnqueue() async throws {
        for round in 0..<50 {
            let queue = Queue(capacity: 1)
            #expect(queue.offerSync(-1))
            let offers = (0..<200).map { Effect.runFork(queue.offer($0)) }
            let received = Recorded()
            let consumer = Effect.runFork(loop(takeAndRecord(queue, received)))
            for (index, fiber) in offers.enumerated() where index % 2 == round % 2 {
                fiber.interruptSync(as: nil)
            }
            let ends = await exits(of: offers)
            #expect(queue.endSync())
            _ = await consumer.awaitExit()
            let delivered = distinct(received.values)
            for (item, exit) in ends.enumerated() {
                #expect(delivered.contains(item) == exit.isSuccess, "offer \(item) ended \(exit)")
            }
        }
    }
}

/// Offers `item` and records it if the queue accepted it, even if the fiber is interrupted as
/// the queue accepts it.
func offerAndRecord(_ queue: Queue, _ item: Any, _ confirmed: Recorded) -> Effect {
    let item = Box(item)
    return .uninterruptibleMask { restore in
        restore(queue.offer(item.value)).flatMap(as: Bool.self) { accepted in
            accepted ? confirmed.record(item.value) : .void
        }
    }
}

/// Takes one item and records it, even if the fiber is interrupted as the item arrives; succeeds
/// with `true`, or with `false` once the queue is done.
func takeAndRecord(_ queue: Queue, _ received: Recorded) -> Effect {
    Effect.uninterruptibleMask { restore in
        restore(queue.take).flatMap { item in received.record(item).as(true) }
    }
    .catch { _ in .succeed(false) }
}

/// Keeps two consumers taking from `queue` while repeatedly interrupting them at random and
/// starting replacements; returns every consumer it started.
private func interruptionStorm(_ queue: Queue, _ received: Recorded, seed: UInt64) async -> [Fiber]
{
    var shuffle = Shuffle(seed: seed)
    var live = (0..<2).map { _ in Effect.runFork(loop(takeAndRecord(queue, received))) }
    var started = live
    for _ in 0..<500 {
        let index = shuffle.below(live.count)
        live[index].interruptSync(as: nil)
        live[index] = Effect.runFork(loop(takeAndRecord(queue, received)))
        started.append(live[index])
        let transient = Effect.runFork(takeAndRecord(queue, received))
        transient.interruptSync(as: nil)
        started.append(transient)
        await Task.yield()
    }
    return started
}
