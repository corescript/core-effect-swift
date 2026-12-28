import CoreEffect

// A step stops with `Done` carrying its final output, as in Effect 4. Swift gives an effect one
// failure type, so a typed step succeeds with a `Result` whose failure is the `Done`, and keeps
// the failure channel for the schedule's own `Failure`, as Effect's `Pull` keeps both.

extension Schedule where Output: Sendable {
    /// What a step decides: to recur with an output after a delay, or to stop with ``Done``
    /// carrying the final output.
    public typealias Decision = Result<(output: Output, delay: Duration), Done<Output>>

    /// The step function of one run: an effect deciding what the schedule does after `input` at
    /// time `now`.
    public typealias Step =
        @Sendable (_ now: Instant, _ input: Input) -> Effect<Decision, Failure, Requirements>

    /// A step function that reads the fiber's clock itself and sleeps for each delay: it
    /// succeeds with the output once the delay has passed, or at once with ``Done`` when the
    /// schedule stops.
    public typealias Pull =
        @Sendable (_ input: Input) -> Effect<Result<Output, Done<Output>>, Failure, Requirements>

    /// A schedule whose runs each start by running `start`, which succeeds with the run's
    /// ``Step``.
    public static func fromStep(_ start: Effect<Step, Failure, Requirements>) -> Schedule {
        Schedule(raw: .fromStep(start.raw.map { erasedStep(try unbox($0, as: Step.self)) }))
    }

    /// An effect that starts a run of this schedule and succeeds with its ``Step``.
    ///
    /// If starting the run fails, the step fails with that cause each time it is called.
    public func toStep() -> Effect<Step, Never, Requirements> {
        Effect(
            raw: raw.toStep()
                .map { value in
                    let step = try unbox(value, as: CoreEffect.Schedule.Step.self)
                    return { now, input in
                        let input = Box(input)
                        return Effect(
                            raw: Self.decision(of: .suspend { try step(now.raw, input.value) }) {
                                let (output, delay) = try unbox($0, as: (Any, Duration).self)
                                return (output: try unbox(output, as: Output.self), delay: delay)
                            }
                        )
                    } as Step
                }
        )
    }

    /// An effect that starts a run of this schedule and succeeds with a ``Pull`` that reads the
    /// fiber's clock, sleeps for each delay and then succeeds with the step's output.
    public func toStepWithSleep() -> Effect<Pull, Never, Requirements> {
        Effect(
            raw: raw.toStepWithSleep()
                .map { value in
                    let pull = try unbox(value, as: CoreEffect.Schedule.Pull.self)
                    return { input in
                        let input = Box(input)
                        return Effect(
                            raw: Self.decision(of: .suspend { try pull(input.value) }) { output in
                                try unbox(output, as: Output.self)
                            }
                        )
                    } as Pull
                }
        )
    }

    /// The erased step that runs the typed `step`.
    private static func erasedStep(_ step: @escaping Step) -> CoreEffect.Schedule.Step {
        { now, input in
            step(Instant(raw: now), try unboxInput(input, as: Input.self)).raw
                .flatMap { decision in
                    switch try unbox(decision, as: Decision.self) {
                    case .success(let recur):
                        .succeed((recur.output, recur.delay) as (Any, Duration))
                    case .failure(let done): .done(done.value)
                    }
                }
        }
    }

    /// The erased step `effect` as one succeeding with a `Result`: what `recur` makes of a
    /// decision to recur, or the typed ``Done`` of a decision to stop.
    private static func decision<Recur>(
        of effect: RawEffect,
        recur: @escaping @Sendable (Any) throws -> Recur
    ) -> RawEffect {
        effect.map { Result<Recur, Done<Output>>.success(try recur($0)) }
            .catchIf(
                { error in RawEffect.isDone(error) },
                { error in
                    let done = try unbox(error, as: CoreEffect.Cause.Done.self)
                    let output = try unbox(done.value.value, as: Output.self)
                    return .succeed(Result<Recur, Done<Output>>.failure(Done(output)))
                }
            )
    }
}
