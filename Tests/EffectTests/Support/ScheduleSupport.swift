import Effect
import EffectTesting
import Synchronization

/// How far a test moves the clock so that every schedule in the schedule tests has finished.
let farFuture = Duration.seconds(10 * 365 * 86_400)

/// Runs `effect` on a forked fiber of a fresh test runtime, moves the clock far ahead, and
/// returns the fiber's exit, as upstream's schedule tests do with an infinite time.
func runToCompletion<Success: Sendable, Failure: Error>(
    _ effect: Effect<Success, Failure, NoRequirements>
) async throws -> Exit<Success, Failure> {
    try await runEffectTest(
        effect.exit.forkChild()
            .flatMap { fiber in TestClock.advance(by: farFuture).andThen(fiber.join) }
    )
}

/// Starts a run of `schedule` and calls its step with each `(milliseconds, input)` pair,
/// describing each decision as `recur(output, delay)` or `done(output)`.
func steps<Output: Sendable, Input: Sendable>(
    _ schedule: Schedule<Output, Input, Never, NoRequirements>,
    _ calls: [(Int, Input)]
) async throws -> [String] {
    try await runEffectTest(
        schedule.toStep()
            .flatMap { step in
                Effect.forEach(calls) { milliseconds, input in
                    step(Instant(millisecondsSinceEpoch: milliseconds), input)
                        .map { decision in
                            switch decision {
                            case .success(let recur): "recur(\(recur.output), \(recur.delay))"
                            case .failure(let done): "done(\(done.value))"
                            }
                        }
                }
            }
    )
}

/// Collects values a callback observes.
final class Observed<Value: Sendable>: Sendable {
    private let storage = Mutex<[Value]>([])

    func append(_ value: Value) {
        storage.withLock { $0.append(value) }
    }

    var values: [Value] {
        storage.withLock { $0 }
    }
}

/// A counter that effects increment.
final class RunCounter: Sendable {
    private let count = Mutex(0)

    /// Adds one and returns the new count.
    func increment() -> Int {
        count.withLock { count in
            count += 1
            return count
        }
    }

    var value: Int {
        count.withLock { $0 }
    }
}
