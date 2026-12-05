import Synchronization

extension Schedule {
    /// Outputs what `transform` makes of each step's ``Metadata``, the final output included.
    public func map(_ transform: @escaping @Sendable (Metadata) throws -> Any) -> Schedule {
        map(effect: { metadata in .succeed(try transform(metadata)) })
    }

    /// Outputs the value of the effect `transform` makes of each step's ``Metadata``, the final
    /// output included.
    public func map(effect transform: @escaping @Sendable (Metadata) throws -> Effect) -> Schedule {
        transformingSteps { step, tracker in
            { now, input in
                let input = Box(input)
                return Schedule.match(
                    try step(now, input.value),
                    onRecur: { output, delay in
                        let metadata = Metadata(
                            tracker.next(now: now, input: input.value),
                            output: output,
                            duration: delay
                        )
                        return try transform(metadata).map { (($0, delay) as (Any, Duration)) }
                    },
                    onDone: { output in
                        let metadata = Metadata(
                            tracker.next(now: now, input: input.value),
                            output: output,
                            duration: .zero
                        )
                        return try transform(metadata).flatMap { .done($0) }
                    }
                )
            }
        }
    }

    /// Runs the effect `body` makes of each step's ``Metadata`` before the schedule recurs.
    public func tap(_ body: @escaping @Sendable (Metadata) throws -> Effect) -> Schedule {
        onRecur { metadata in try body(metadata).as((metadata.output, metadata.duration)) }
    }

    /// Recurs only while `predicate` holds for each step's ``Metadata``; stops with the step's
    /// output once it does not.
    public func `while`(_ predicate: @escaping @Sendable (Metadata) throws -> Bool) -> Schedule {
        `while`(effect: { .succeed(try predicate($0)) })
    }

    /// Recurs only while the effect `predicate` makes of each step's ``Metadata`` succeeds with
    /// `true`.
    public func `while`(effect predicate: @escaping @Sendable (Metadata) throws -> Effect)
        -> Schedule
    {
        onRecur { metadata in
            try predicate(metadata).flatMap { holds in
                try Box(holds).unbox(as: Bool.self)
                    ? Schedule.recur(metadata.output, after: metadata.duration)
                    : .done(metadata.output)
            }
        }
    }

    /// Recurs at most `times` more times, and only while the time since the first input is at
    /// most `duration`; `nil` leaves that limit out.
    public func upTo(times: Int? = nil, duration: Duration? = nil) -> Schedule {
        `while` { metadata in
            (times.map { metadata.attempt <= $0 } ?? true)
                && (duration.map { metadata.elapsed <= $0 } ?? true)
        }
    }

    /// Replaces each delay with the duration the effect `transform` makes of the step's
    /// ``Metadata`` succeeds with.
    public func modifyDelay(_ transform: @escaping @Sendable (Metadata) throws -> Effect)
        -> Schedule
    {
        onRecur { metadata in
            try transform(metadata).map { delay in
                (metadata.output, try Box(delay).unbox(as: Duration.self)) as (Any, Duration)
            }
        }
    }

    /// Adds to each delay the duration the effect `transform` makes of the step's ``Metadata``
    /// succeeds with.
    public func addDelay(_ transform: @escaping @Sendable (Metadata) throws -> Effect)
        -> Schedule
    {
        modifyDelay { metadata in
            try transform(metadata).map { try Box($0).unbox(as: Duration.self) + metadata.duration }
        }
    }

    /// Scales each delay by a random factor between 0.8 and 1.2, drawn from the fiber's
    /// ``Random`` generator.
    public func jittered() -> Schedule {
        modifyDelay { metadata in
            Effect.randomDouble.map { draw in
                let draw = draw as! Double
                return metadata.duration * (0.8 * (1 - draw) + 1.2 * draw)
            }
        }
    }

    /// Outputs each input instead of the schedule's output, the final output included.
    public func passthrough() -> Schedule {
        transformingSteps { step, _ in
            { now, input in
                let input = Box(input)
                return Schedule.match(
                    try step(now, input.value),
                    onRecur: { _, delay in Schedule.recur(input.value, after: delay) },
                    onDone: { _ in .done(input.value) }
                )
            }
        }
    }

    /// Outputs every output so far, in order, as an `[Any]`.
    public func collectOutputs() -> Schedule {
        transformingSteps { step, tracker in
            let outputs = OutputLog()
            return { now, input in
                Schedule.match(
                    try step(now, input),
                    onRecur: { output, delay in Schedule.recur(outputs.adding(output), after: delay)
                    },
                    onDone: { output in .done(outputs.adding(output)) }
                )
            }
        }
    }

    /// Transforms the decisions that recur with the effect `transform` makes of their
    /// ``Metadata``, which succeeds with a new decision or fails with ``Cause/Done``.
    private func onRecur(_ transform: @escaping @Sendable (Metadata) throws -> Effect) -> Schedule {
        transformingSteps { step, tracker in
            { now, input in
                let input = Box(input)
                return try step(now, input.value).flatMap { decision in
                    let (output, delay) = try Schedule.decision(decision)
                    let metadata = Metadata(
                        tracker.next(now: now, input: input.value),
                        output: output,
                        duration: delay
                    )
                    return try transform(metadata)
                }
            }
        }
    }

    /// A schedule whose runs start a run of this one and wrap its step with `transform`, which
    /// also receives a fresh ``MetadataTracker`` for the run.
    func transformingSteps(
        _ transform: @escaping @Sendable (_ step: @escaping Step, MetadataTracker) -> Step
    ) -> Schedule {
        .fromStep(
            toStep().map { step in transform(try Box(step).unbox(as: Step.self), MetadataTracker())
            }
        )
    }

    /// Runs `effect`, a step's decision, with `onRecur` when it recurs and `onDone` when it
    /// stops; any other failure propagates.
    static func match(
        _ effect: Effect,
        onRecur: @escaping @Sendable (Any, Duration) throws -> Effect,
        onDone: @escaping @Sendable (Any) throws -> Effect
    ) -> Effect {
        effect.foldCause(
            onFailure: { cause in
                guard let done = cause.done else { return .failCause(cause) }
                return try onDone(done.value.value)
            },
            onSuccess: { decision in
                let (output, delay) = try Schedule.decision(decision)
                return try onRecur(output, delay)
            }
        )
    }
}

extension Cause {
    /// The ``Done`` signal this cause fails with, when its typed failure is one.
    var done: Done? {
        guard case .recover(let error) = recovery else { return nil }
        return error.value as? Done
    }
}

/// The outputs of one run of ``Schedule/collectOutputs()``.
private final class OutputLog: Sendable {
    private let outputs = Mutex<[Box]>([])

    func adding(_ output: Any) -> [Any] {
        outputs.withLock { outputs in
            outputs.append(Box(output))
            return outputs.map(\.value)
        }
    }
}
