import Foundation

/// The system's clock: the time is the wall clock's, and sleeps wait on `ContinuousClock`.
///
/// It is the default value of ``References/clock``. A sleep runs on a Swift task that prefers the
/// fiber's executor; interrupting the sleep cancels that task, so no timer outlives it.
public struct LiveClock: Clock {
    /// Creates the system clock.
    public init() {}

    /// The wall-clock time now.
    public var now: Instant {
        var time = timespec()
        clock_gettime(CLOCK_REALTIME, &time)
        return Instant(
            durationSinceEpoch: .seconds(Int64(time.tv_sec)) + .nanoseconds(Int64(time.tv_nsec))
        )
    }

    /// Sleeps for `duration` on `ContinuousClock`; a duration of zero or less only yields, as in
    /// Effect.
    public func sleep(for duration: Duration) -> Effect {
        guard duration > .zero else { return .yieldNow }
        return Effect(
            .withLoop { loop in
                let executor = loop.executor
                return .callback { resume in
                    let timer = Task(executorPreference: executor) {
                        guard (try? await Task.sleep(for: duration)) != nil else { return }
                        resume(.void)
                    }
                    return .sync { timer.cancel() }
                }
            }
        )
    }
}
