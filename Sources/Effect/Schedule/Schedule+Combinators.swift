import CoreEffect

// Each combinator wraps the erased one; its callbacks see each step's typed `Metadata`, and the
// effects they return run with the schedule's own failure and requirements.

extension Schedule {
    /// Outputs what `transform` makes of each step's ``Metadata``, the final output included.
    public func map<NewOutput>(
        _ transform: @escaping @Sendable (Metadata) -> NewOutput
    ) -> Schedule<NewOutput, Input, Failure, Requirements> {
        Schedule<NewOutput, Input, Failure, Requirements>(
            raw: raw.map { transform(try Metadata(raw: $0)) }
        )
    }

    /// Outputs the value of the effect `transform` makes of each step's ``Metadata``, the final
    /// output included.
    public func map<NewOutput>(
        effect transform:
            @escaping @Sendable (Metadata) -> Effect<NewOutput, Failure, Requirements>
    ) -> Schedule<NewOutput, Input, Failure, Requirements> {
        Schedule<NewOutput, Input, Failure, Requirements>(
            raw: raw.map(effect: { transform(try Metadata(raw: $0)).raw })
        )
    }

    /// Runs the effect `body` makes of each step's ``Metadata`` before the schedule recurs.
    public func tap<Ignored>(
        _ body: @escaping @Sendable (Metadata) -> Effect<Ignored, Failure, Requirements>
    ) -> Schedule {
        Schedule(raw: raw.tap { body(try Metadata(raw: $0)).raw })
    }

    /// Recurs only while `predicate` holds for each step's ``Metadata``; stops with the step's
    /// output once it does not.
    public func `while`(_ predicate: @escaping @Sendable (Metadata) -> Bool) -> Schedule {
        Schedule(raw: raw.while { predicate(try Metadata(raw: $0)) })
    }

    /// Recurs only while the effect `predicate` makes of each step's ``Metadata`` succeeds with
    /// `true`.
    public func `while`(
        effect predicate: @escaping @Sendable (Metadata) -> Effect<Bool, Failure, Requirements>
    ) -> Schedule {
        Schedule(raw: raw.while(effect: { predicate(try Metadata(raw: $0)).raw }))
    }

    /// Recurs at most `times` more times, and only while the time since the first input is at
    /// most `duration`; `nil` leaves that limit out.
    public func upTo(times: Int? = nil, duration: Duration? = nil) -> Schedule {
        Schedule(raw: raw.upTo(times: times, duration: duration))
    }

    /// Replaces each delay with the duration the effect `transform` makes of the step's
    /// ``Metadata`` succeeds with.
    public func modifyDelay(
        _ transform: @escaping @Sendable (Metadata) -> Effect<Duration, Failure, Requirements>
    ) -> Schedule {
        Schedule(raw: raw.modifyDelay { transform(try Metadata(raw: $0)).raw })
    }

    /// Adds to each delay the duration the effect `transform` makes of the step's ``Metadata``
    /// succeeds with.
    public func addDelay(
        _ transform: @escaping @Sendable (Metadata) -> Effect<Duration, Failure, Requirements>
    ) -> Schedule {
        Schedule(raw: raw.addDelay { transform(try Metadata(raw: $0)).raw })
    }

    /// Scales each delay by a random factor between 0.8 and 1.2, drawn from the fiber's
    /// ``Random`` generator.
    public func jittered() -> Schedule {
        Schedule(raw: raw.jittered())
    }

    /// Outputs each input instead of the schedule's output, the final output included.
    public func passthrough() -> Schedule<Input, Input, Failure, Requirements> {
        Schedule<Input, Input, Failure, Requirements>(raw: raw.passthrough())
    }

    /// Outputs every output so far, in order.
    public func collectOutputs() -> Schedule<[Output], Input, Failure, Requirements> {
        Schedule<[Output], Input, Failure, Requirements>(raw: raw.collectOutputs())
    }
}
