import CoreEffect
import CoreEffectTesting
import Synchronization

/// How far ahead of its start a test moves the clock, so that every schedule in these tests has
/// finished by then.
let farFuture = Duration.seconds(10 * 365 * 86_400)

/// Runs `effect` on a forked fiber of a fresh test runtime starting at `start`, moves the clock
/// far ahead, and returns the fiber's value as `Value`, as upstream's schedule tests do with an
/// infinite time.
func runToCompletion<Value>(
    _ effect: Effect,
    from start: Instant = .epoch,
    as type: Value.Type = Value.self
) async throws -> Value {
    let program = TestClock.setTime(to: start)
        .andThen(effect.forkChild())
        .flatMap(as: Fiber.self) { fiber in
            TestClock.setTime(to: start.advanced(by: farFuture)).andThen(fiber.join)
        }
    return try Box(try await runTest(program)).unbox(as: Value.self)
}

/// The delays a run of `schedule` decides for `count` inputs of `()`, with a final zero when it
/// stops, as upstream's `runDelays` collects them.
func runDelays(
    _ schedule: Schedule,
    count: Int,
    from start: Instant = .epoch
) async throws -> [Duration] {
    let delays = schedule.toStepWithMetadata()
        .flatMap { pull in collectDelays(try Box(pull).unbox(as: Schedule.Pull.self), count, []) }
    return try await runToCompletion(delays, from: start, as: [Duration].self)
}

private func collectDelays(_ pull: @escaping Schedule.Pull, _ remaining: Int, _ delays: [Duration])
    -> Effect
{
    guard remaining > 0 else { return .succeed(delays) }
    return Effect.suspend { try pull(()) }
        .foldCause(
            onFailure: { cause in
                guard cause.failures.first is Cause.Done else { return .failCause(cause) }
                return .succeed(delays + [.zero])
            },
            onSuccess: { metadata in
                let delay = (metadata as! Schedule.Metadata).duration
                return collectDelays(pull, remaining - 1, delays + [delay])
            }
        )
}

/// The result of one call of a schedule's step: its decision, or the output it stopped with.
enum StepResult: Equatable, CustomStringConvertible {
    case recur(String, Duration)
    case done(String)

    var description: String {
        switch self {
        case .recur(let output, let delay): "recur(\(output), \(delay))"
        case .done(let output): "done(\(output))"
        }
    }
}

/// Starts a run of `schedule` and calls its step with each `(milliseconds, input)` pair,
/// describing each decision's output with `String(describing:)`.
func steps(_ schedule: Schedule, _ calls: [(Int, Any)]) async throws -> [StepResult] {
    let boxed = calls.map { ($0.0, Box($0.1)) }
    let program = schedule.toStep()
        .flatMap { step in
            let step = try Box(step).unbox(as: Schedule.Step.self)
            return Effect.forEach(boxed) { call, _ in
                let (millis, input) = call as! (Int, Box)
                return try step(Instant(millisecondsSinceEpoch: millis), input.value)
                    .foldCause(
                        onFailure: { cause in
                            guard let done = cause.failures.first as? Cause.Done else {
                                return .failCause(cause)
                            }
                            return .succeed(StepResult.done(String(describing: done.value.value)))
                        },
                        onSuccess: { decision in
                            let (output, delay) = decision as! (Any, Duration)
                            return .succeed(
                                StepResult.recur(String(describing: output), delay)
                            )
                        }
                    )
            }
        }
    return try Box(try await runTest(program)).unbox(as: [Any].self).map { $0 as! StepResult }
}

/// Collects the metadata a combinator observes.
final class MetadataLog: Sendable {
    private let storage = Mutex<[Schedule.Metadata]>([])

    func append(_ metadata: Schedule.Metadata) {
        storage.withLock { $0.append(metadata) }
    }

    var entries: [Schedule.Metadata] {
        storage.withLock { $0 }
    }
}
