import CoreEffect
import Synchronization
import Testing

/// A value an effect claims, such as a queue item or semaphore permits, must reach the
/// continuation that receives it even when an interruption lands right after the claim, as in
/// Effect, where a primitive hands its result to the continuation in the same step.
@Suite("Claimed value delivery")
struct ClaimDeliveryTests {
    @Test("a value a sync effect claims reaches its continuation despite an interruption")
    func syncClaimReachesContinuation() async {
        await assertEveryClaimRecorded { counter in .sync { counter.claim() } }
    }

    @Test("a value a callback claims at registration reaches its continuation")
    func callbackClaimReachesContinuation() async {
        await assertEveryClaimRecorded { counter in
            .callback { resume in
                resume(.succeed(counter.claim()))
                return nil
            }
        }
    }

    /// Repeatedly interrupts a fiber that claims values in an interruptible region and records
    /// each one uninterruptibly, and checks that every claimed value was recorded.
    private func assertEveryClaimRecorded(
        _ claim: @escaping @Sendable (ClaimCounter) -> Effect
    ) async {
        for _ in 0..<300 {
            let counter = ClaimCounter()
            let fiber = Effect.runFork(Self.claimForever(claim(counter), counter))
            while counter.claimed < 20 { await Task.yield() }
            fiber.interruptSync(as: nil)
            _ = await fiber.awaitExit()
            #expect(counter.claimed == counter.recorded)
            if counter.claimed != counter.recorded { return }
        }
    }

    private static func claimForever(_ claim: Effect, _ counter: ClaimCounter) -> Effect {
        Effect.uninterruptibleMask { restore in
            restore(claim).flatMap { _ in .sync { counter.record() } }
        }
        .flatMap { _ in claimForever(claim, counter) }
    }
}

private final class ClaimCounter: Sendable {
    private let claims = Atomic<Int>(0)
    private let records = Atomic<Int>(0)

    var claimed: Int { claims.load(ordering: .acquiring) }
    var recorded: Int { records.load(ordering: .acquiring) }

    func claim() -> Int {
        claims.wrappingAdd(1, ordering: .acquiringAndReleasing).newValue
    }

    func record() {
        records.wrappingAdd(1, ordering: .acquiringAndReleasing)
    }
}
