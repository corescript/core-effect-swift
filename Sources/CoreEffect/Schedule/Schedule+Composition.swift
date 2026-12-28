import Synchronization

extension Schedule {
    /// Runs every schedule on each input and recurs while all of them recur, after the longest
    /// of their delays, which it outputs; stops as soon as one of them stops.
    ///
    /// This is Effect 4's replacement for `intersect`.
    public static func max(_ schedules: [Schedule]) -> Schedule {
        combiningDelays(schedules) { delays in
            delays.contains { $0 == nil } ? nil : delays.compactMap { $0 }.max()
        }
    }

    /// Runs every schedule on each input and recurs while any of them recurs, after the
    /// shortest delay among those that recur, which it outputs; stops once all have stopped.
    ///
    /// This is Effect 4's replacement for `union`.
    public static func min(_ schedules: [Schedule]) -> Schedule {
        combiningDelays(schedules) { delays in delays.compactMap { $0 }.min() }
    }

    private static func combiningDelays(
        _ schedules: [Schedule],
        _ combine: @escaping @Sendable ([Duration?]) -> Duration?
    ) -> Schedule {
        fromStep(
            Effect.forEach(schedules) { schedule, _ in (schedule as! Schedule).toStep() }
                .map { steps in
                    let steps = try (steps as! [Any]).map { try Box($0).unbox(as: Step.self) }
                    return { now, input in
                        let input = Box(input)
                        return Effect.forEach(steps) { step, _ in
                            Schedule.match(
                                try (step as! Step)(now, input.value),
                                onRecur: { _, delay in .succeed(delay) },
                                onDone: { _ in .succeed(()) }
                            )
                        }
                        .flatMap { delays in
                            let delay = combine((delays as! [Any]).map { $0 as? Duration })
                            guard let delay else { return .done(Duration.zero) }
                            return recur(delay, after: delay)
                        }
                    } as Step
                }
        )
    }

    /// Runs this schedule until it stops, then `other`; outputs whichever schedule's output,
    /// stopping when `other` does.
    ///
    /// This is Effect 4's replacement for `andThen`.
    public func concat(_ other: Schedule) -> Schedule {
        concatResult(other).map { metadata in
            switch metadata.output as! ConcatOutput {
            case .first(let output), .second(let output): output.value
            }
        }
    }

    /// Runs this schedule until it stops, then `other`; outputs a ``ConcatOutput`` telling which
    /// schedule produced each output.
    ///
    /// This is Effect 4's replacement for `andThenEither`.
    public func concatResult(_ other: Schedule) -> Schedule {
        let first = map { ConcatOutput.first(Box($0.output)) }
        let second = other.map { ConcatOutput.second(Box($0.output)) }
        return .fromStep(
            .sync {
                let phase = ConcatPhase()
                return { now, input in try phase.step(now, input, first: first, second: second) }
                    as Step
            }
        )
    }

    /// Which schedule of a ``Schedule/concatResult(_:)`` produced an output.
    public enum ConcatOutput: Sendable {
        /// An output of the first schedule.
        case first(Box)
        /// An output of the second schedule.
        case second(Box)
    }
}

/// The state of one run of a concatenation: which side runs, and its step once started.
private final class ConcatPhase: Sendable {
    private let state = Mutex<(onSecond: Bool, step: Schedule.Step?)>((false, nil))

    func step(_ now: Instant, _ input: Any, first: Schedule, second: Schedule) throws -> Effect {
        let (onSecond, current) = state.withLock { ($0.onSecond, $0.step) }
        let input = Box(input)
        if let current {
            guard !onSecond else { return try current(now, input.value) }
            return Schedule.match(
                try current(now, input.value),
                onRecur: { output, delay in Schedule.recur(output, after: delay) },
                onDone: { _ in
                    self.state.withLock { $0 = (true, nil) }
                    return try self.step(now, input.value, first: first, second: second)
                }
            )
        }
        return (onSecond ? second : first).toStep()
            .flatMap { step in
                self.state.withLock { $0.step = (step as! Schedule.Step) }
                return try self.step(now, input.value, first: first, second: second)
            }
    }
}
