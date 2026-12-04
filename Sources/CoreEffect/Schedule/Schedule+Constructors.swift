import Foundation
import Synchronization

extension Schedule {
    /// Recurs forever with no delay; outputs the number of recurrences so far, from 0.
    public static var forever: Schedule {
        spaced(by: .zero)
    }

    /// Recurs `times` times with no delay, then stops; outputs the number of recurrences so far.
    public static func recurs(_ times: Int) -> Schedule {
        forever.while { $0.attempt <= times }
    }

    /// Recurs once with no delay, outputting `()`.
    public static var once: Schedule {
        recurs(1).map { _ in () }
    }

    /// Recurs forever, waiting `duration` before each recurrence; outputs the number of
    /// recurrences so far.
    public static func spaced(by duration: Duration) -> Schedule {
        withMetadata { metadata in recur(metadata.attempt - 1, after: duration) }
    }

    /// Recurs forever on a fixed interval: each recurrence waits until the next multiple of
    /// `interval` since the first input, or recurs at once when the last run overran a whole
    /// interval, without piling up missed runs; outputs the number of recurrences so far.
    public static func fixed(every interval: Duration) -> Schedule {
        fromStepWithMetadata(
            .sync {
                let lastRun = Mutex(Duration.zero)
                return { metadata in
                    let recurrences = metadata.attempt - 1
                    guard interval > .zero else { return recur(recurrences, after: .zero) }
                    let delay = lastRun.withLock { lastRun in
                        guard metadata.attempt > 1 else {
                            lastRun = interval
                            return interval
                        }
                        let elapsed = metadata.elapsed
                        let runningBehind = elapsed > lastRun + interval
                        let boundary = interval - elapsed.remainder(dividingBy: interval)
                        let delay = runningBehind ? .zero : boundary
                        lastRun = elapsed + delay
                        return delay
                    }
                    return recur(recurrences, after: delay)
                } as MetadataStep
            }
        )
    }

    /// Recurs forever, waiting until the end of the current window of length `interval`
    /// counted from the first input; outputs the number of recurrences so far.
    public static func windowed(every interval: Duration) -> Schedule {
        withMetadata { metadata in
            let recurrences = metadata.attempt - 1
            guard interval > .zero else { return recur(recurrences, after: .zero) }
            return recur(
                recurrences,
                after: interval - metadata.elapsed.remainder(dividingBy: interval)
            )
        }
    }

    /// Recurs forever, waiting `base` × `factor`^(n − 1) before the nth recurrence; outputs
    /// the delay.
    public static func exponential(base: Duration, factor: Double = 2) -> Schedule {
        withMetadata { metadata in
            let delay = base * pow(factor, Double(metadata.attempt - 1))
            return recur(delay, after: delay)
        }
    }

    /// Recurs forever, waiting the Fibonacci multiples of `base`: `base`, `base`, 2 × `base`,
    /// 3 × `base`, 5 × `base`, …; outputs the delay.
    public static func fibonacci(base: Duration) -> Schedule {
        fromStep(
            .sync {
                let pair = Mutex((previous: Duration.zero, current: base))
                return { _, _ in
                    let delay = pair.withLock { pair in
                        let delay = pair.current
                        pair = (delay, pair.previous + delay)
                        return delay
                    }
                    return recur(delay, after: delay)
                } as Step
            }
        )
    }

    /// Recurs forever, waiting n × `base` before the nth recurrence; outputs the delay.
    public static func linear(base: Duration) -> Schedule {
        withMetadata { metadata in
            let delay = base * metadata.attempt
            return recur(delay, after: delay)
        }
    }

    /// Recurs once after `delay`, then stops; outputs the delay.
    ///
    /// This is Effect 4's `Schedule.duration`.
    public static func fromDelay(_ delay: Duration) -> Schedule {
        withMetadata { metadata in
            metadata.attempt == 1 ? recur(delay, after: delay) : .done(Duration.zero)
        }
    }

    /// Recurs with no delay while the time since the first input is at most `duration`;
    /// outputs the elapsed time.
    public static func during(_ duration: Duration) -> Schedule {
        withMetadata { metadata in
            metadata.elapsed > duration
                ? .done(metadata.elapsed) : recur(metadata.elapsed, after: .zero)
        }
    }

    /// Recurs forever with no delay, outputting each input.
    public static var identity: Schedule {
        fromStep(.succeed({ _, input in recur(input, after: .zero) } as Step))
    }

    /// Recurs forever with no delay, outputting `initial`, then `next(initial)`, then
    /// `next(next(initial))`, ….
    public static func unfold(
        _ initial: Any,
        _ next: @escaping @Sendable (Any) throws -> Any
    ) -> Schedule {
        let initial = Box(initial)
        return fromStep(
            .sync {
                let state = Mutex(initial)
                return { _, _ in
                    .suspend {
                        let output = state.withLock { $0 }
                        let following = Box(try next(output.value))
                        state.withLock { $0 = following }
                        return recur(output.value, after: .zero)
                    }
                } as Step
            }
        )
    }

    /// A stateless schedule deciding with `decide` from each input's metadata.
    static func withMetadata(
        _ decide: @escaping @Sendable (InputMetadata) throws -> Effect
    ) -> Schedule {
        fromStepWithMetadata(.succeed(decide as MetadataStep))
    }
}

extension Duration {
    /// The remainder of dividing this duration by `divisor`, with the sign of this duration.
    func remainder(dividingBy divisor: Duration) -> Duration {
        let (quotient, _) = attoseconds.quotientAndRemainder(dividingBy: divisor.attoseconds)
        return self - divisor * quotient
    }
}
