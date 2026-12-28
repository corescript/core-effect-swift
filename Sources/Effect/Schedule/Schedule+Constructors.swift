import CoreEffect

// Each constructor comes twice, as `Effect`'s do: an overload for schedules that run no failing
// effects and need no services, which is what a schedule passed to `retry` or `repeat` usually
// is, and a disfavored one for any failure and requirements, which a combinator's callback or a
// contextual type selects. `Input` is free in both and comes from where the schedule is used.

extension Schedule where Output == Int, Failure == Never, Requirements == NoRequirements {
    /// Recurs forever with no delay; outputs the number of recurrences so far, from 0.
    public static var forever: Schedule { Schedule(raw: .forever) }

    /// Recurs `times` times with no delay, then stops; outputs the number of recurrences so far.
    public static func recurs(_ times: Int) -> Schedule {
        Schedule(raw: .recurs(times))
    }

    /// Recurs forever, waiting `duration` before each recurrence; outputs the number of
    /// recurrences so far.
    public static func spaced(by duration: Duration) -> Schedule {
        Schedule(raw: .spaced(by: duration))
    }

    /// Recurs forever on a fixed interval: each recurrence waits until the next multiple of
    /// `interval` since the first input, or recurs at once when the last run overran a whole
    /// interval, without piling up missed runs; outputs the number of recurrences so far.
    public static func fixed(every interval: Duration) -> Schedule {
        Schedule(raw: .fixed(every: interval))
    }

    /// Recurs forever, waiting until the end of the current window of length `interval` counted
    /// from the first input; outputs the number of recurrences so far.
    public static func windowed(every interval: Duration) -> Schedule {
        Schedule(raw: .windowed(every: interval))
    }
}

extension Schedule where Output == Void, Failure == Never, Requirements == NoRequirements {
    /// Recurs once with no delay, then stops; outputs `()`.
    public static var once: Schedule { Schedule(raw: .once) }
}

extension Schedule where Output == Duration, Failure == Never, Requirements == NoRequirements {
    /// Recurs forever, waiting `base` × `factor`^(n − 1) before the nth recurrence; outputs the
    /// delay.
    public static func exponential(base: Duration, factor: Double = 2) -> Schedule {
        Schedule(raw: .exponential(base: base, factor: factor))
    }

    /// Recurs forever, waiting the Fibonacci multiples of `base`: `base`, `base`, 2 × `base`,
    /// 3 × `base`, 5 × `base`, …; outputs the delay.
    public static func fibonacci(base: Duration) -> Schedule {
        Schedule(raw: .fibonacci(base: base))
    }

    /// Recurs forever, waiting n × `base` before the nth recurrence; outputs the delay.
    public static func linear(base: Duration) -> Schedule {
        Schedule(raw: .linear(base: base))
    }

    /// Recurs once after `delay`, then stops; outputs the delay.
    ///
    /// This is Effect 4's `Schedule.duration`.
    public static func fromDelay(_ delay: Duration) -> Schedule {
        Schedule(raw: .fromDelay(delay))
    }

    /// Recurs with no delay while the time since the first input is at most `duration`;
    /// outputs the elapsed time.
    public static func during(_ duration: Duration) -> Schedule {
        Schedule(raw: .during(duration))
    }

    /// Recurs forever, waiting until `cron` next fires after each input; outputs the delay, and
    /// stops when the cron never fires again.
    public static func cron(_ cron: Cron) -> Schedule {
        Schedule(raw: .cron(cron.raw))
    }
}

extension Schedule
where Output == Duration, Failure == CronParseError, Requirements == NoRequirements {
    /// Recurs on the cron expression `expression`, read in the time zone `timeZoneIdentifier`
    /// (the host's when `nil`), as `cron(_:)` with a `Cron` does.
    ///
    /// An invalid expression fails the schedule's first step with a ``CronParseError``, as in
    /// Effect; parse it with ``Cron/parse(_:timeZoneIdentifier:)`` to fail earlier instead.
    public static func cron(_ expression: String, timeZoneIdentifier: String? = nil) -> Schedule {
        Schedule(raw: cronSchedule(expression, timeZoneIdentifier))
    }
}

extension Schedule where Output == Input, Failure == Never, Requirements == NoRequirements {
    /// Recurs forever with no delay, outputting each input.
    public static var identity: Schedule { Schedule(raw: .identity) }
}

extension Schedule where Failure == Never, Requirements == NoRequirements {
    /// Recurs forever with no delay, outputting `initial`, then `next(initial)`, then
    /// `next(next(initial))`, ….
    public static func unfold(
        _ initial: Output,
        _ next: @escaping @Sendable (Output) -> Output
    ) -> Schedule {
        Schedule(raw: unfoldSchedule(initial, next))
    }
}

extension Schedule where Output == Int {
    /// Recurs forever with no delay; outputs the number of recurrences so far.
    @_disfavoredOverload
    public static var forever: Schedule { Schedule(raw: .forever) }

    /// Recurs `times` times with no delay, then stops.
    @_disfavoredOverload
    public static func recurs(_ times: Int) -> Schedule {
        Schedule(raw: .recurs(times))
    }

    /// Recurs forever, waiting `duration` before each recurrence.
    @_disfavoredOverload
    public static func spaced(by duration: Duration) -> Schedule {
        Schedule(raw: .spaced(by: duration))
    }

    /// Recurs forever on a fixed interval.
    @_disfavoredOverload
    public static func fixed(every interval: Duration) -> Schedule {
        Schedule(raw: .fixed(every: interval))
    }

    /// Recurs forever, waiting until the end of the current window of length `interval`.
    @_disfavoredOverload
    public static func windowed(every interval: Duration) -> Schedule {
        Schedule(raw: .windowed(every: interval))
    }
}

extension Schedule where Output == Void {
    /// Recurs once with no delay, then stops.
    @_disfavoredOverload
    public static var once: Schedule { Schedule(raw: .once) }
}

extension Schedule where Output == Duration {
    /// Recurs forever, waiting `base` × `factor`^(n − 1) before the nth recurrence.
    @_disfavoredOverload
    public static func exponential(base: Duration, factor: Double = 2) -> Schedule {
        Schedule(raw: .exponential(base: base, factor: factor))
    }

    /// Recurs forever, waiting the Fibonacci multiples of `base`.
    @_disfavoredOverload
    public static func fibonacci(base: Duration) -> Schedule {
        Schedule(raw: .fibonacci(base: base))
    }

    /// Recurs forever, waiting n × `base` before the nth recurrence.
    @_disfavoredOverload
    public static func linear(base: Duration) -> Schedule {
        Schedule(raw: .linear(base: base))
    }

    /// Recurs once after `delay`, then stops.
    @_disfavoredOverload
    public static func fromDelay(_ delay: Duration) -> Schedule {
        Schedule(raw: .fromDelay(delay))
    }

    /// Recurs with no delay while the time since the first input is at most `duration`.
    @_disfavoredOverload
    public static func during(_ duration: Duration) -> Schedule {
        Schedule(raw: .during(duration))
    }

    /// Recurs forever, waiting until `cron` next fires after each input.
    @_disfavoredOverload
    public static func cron(_ cron: Cron) -> Schedule {
        Schedule(raw: .cron(cron.raw))
    }
}

extension Schedule where Output == Duration, Failure == CronParseError {
    /// Recurs on the cron expression `expression`; an invalid one fails the first step.
    @_disfavoredOverload
    public static func cron(_ expression: String, timeZoneIdentifier: String? = nil) -> Schedule {
        Schedule(raw: cronSchedule(expression, timeZoneIdentifier))
    }
}

extension Schedule where Output == Input {
    /// Recurs forever with no delay, outputting each input.
    @_disfavoredOverload
    public static var identity: Schedule { Schedule(raw: .identity) }
}

extension Schedule {
    /// Recurs forever with no delay, outputting `initial`, then `next(initial)`, ….
    @_disfavoredOverload
    public static func unfold(
        _ initial: Output,
        _ next: @escaping @Sendable (Output) -> Output
    ) -> Schedule {
        Schedule(raw: unfoldSchedule(initial, next))
    }
}

private func cronSchedule(_ expression: String, _ timeZone: String?) -> CoreEffect.Schedule {
    .fromStep(
        .suspend {
            do throws(CoreEffect.CronParseError) {
                let cron = try CoreEffect.Cron.parse(expression, timeZoneIdentifier: timeZone)
                return CoreEffect.Schedule.cron(cron).toStep()
            } catch {
                return .fail(CronParseError(raw: error))
            }
        }
    )
}

private func unfoldSchedule<Output>(
    _ initial: Output,
    _ next: @escaping @Sendable (Output) -> Output
) -> CoreEffect.Schedule {
    .unfold(initial) { next(try unbox($0, as: Output.self)) }
}
