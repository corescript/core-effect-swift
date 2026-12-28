import CoreEffect

extension Schedule where Output == Duration {
    /// Runs every schedule on each input and recurs while all of them recur, after the longest
    /// of their delays, which it outputs; stops as soon as one of them stops.
    ///
    /// This is Effect 4's replacement for `intersect`. The schedules may output different types.
    public static func max<FirstOutput, each OtherOutput>(
        _ first: Schedule<FirstOutput, Input, Failure, Requirements>,
        _ others: repeat Schedule<each OtherOutput, Input, Failure, Requirements>
    ) -> Schedule {
        Schedule(raw: .max(rawSchedules(first, repeat each others)))
    }

    /// Runs every schedule on each input and recurs while any of them recurs, after the
    /// shortest delay among those that recur, which it outputs; stops once all have stopped.
    ///
    /// This is Effect 4's replacement for `union`. The schedules may output different types.
    public static func min<FirstOutput, each OtherOutput>(
        _ first: Schedule<FirstOutput, Input, Failure, Requirements>,
        _ others: repeat Schedule<each OtherOutput, Input, Failure, Requirements>
    ) -> Schedule {
        Schedule(raw: .min(rawSchedules(first, repeat each others)))
    }

    private static func rawSchedules<FirstOutput, each OtherOutput>(
        _ first: Schedule<FirstOutput, Input, Failure, Requirements>,
        _ others: repeat Schedule<each OtherOutput, Input, Failure, Requirements>
    ) -> [CoreEffect.Schedule] {
        var schedules = [first.raw]
        for other in repeat each others { schedules.append(other.raw) }
        return schedules
    }
}

extension Schedule {
    /// Which schedule of a ``concatResult(_:)`` produced an output: the first, outputting
    /// `Output`, or the second, outputting `SecondOutput`.
    public enum ConcatOutput<SecondOutput> {
        /// An output of the first schedule.
        case first(Output)
        /// An output of the second schedule.
        case second(SecondOutput)
    }

    /// Runs this schedule until it stops, then `other`; outputs whichever schedule's output,
    /// stopping when `other` does.
    ///
    /// This is Effect 4's replacement for `andThen`.
    public func concat(_ other: Schedule) -> Schedule {
        Schedule(raw: raw.concat(other.raw))
    }

    /// Runs this schedule until it stops, then `other`; outputs a ``ConcatOutput`` telling which
    /// schedule produced each output.
    ///
    /// This is Effect 4's replacement for `andThenEither`, whose `Result` this enumeration
    /// replaces: Swift's `Result` needs an error type on one side.
    public func concatResult<SecondOutput>(
        _ other: Schedule<SecondOutput, Input, Failure, Requirements>
    ) -> Schedule<ConcatOutput<SecondOutput>, Input, Failure, Requirements> {
        Schedule<ConcatOutput<SecondOutput>, Input, Failure, Requirements>(
            raw: raw.concatResult(other.raw)
                .map { metadata in
                    switch try unbox(metadata.output, as: CoreEffect.Schedule.ConcatOutput.self) {
                    case .first(let output):
                        ConcatOutput<SecondOutput>.first(try output.unbox(as: Output.self))
                    case .second(let output):
                        ConcatOutput<SecondOutput>.second(try output.unbox(as: SecondOutput.self))
                    }
                }
        )
    }
}

extension Schedule.ConcatOutput: Sendable where Output: Sendable, SecondOutput: Sendable {}

extension Schedule.ConcatOutput: Equatable where Output: Equatable, SecondOutput: Equatable {}
