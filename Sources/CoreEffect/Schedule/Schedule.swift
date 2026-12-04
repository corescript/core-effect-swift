import Synchronization

/// A recurrence policy, as Effect 4's `Schedule`: after each input it decides whether to recur,
/// after what delay, and with what output.
///
/// A schedule is a description. Each use starts a *run* of it, which builds a fresh ``Step``
/// with its own state. A step receives the current time and an input, the value of each run of
/// an effect ``Effect/repeat(_:)`` repeats or the error of each failure ``Effect/retry(_:)``
/// retries, and returns an effect that either succeeds with `(output, delay)` as an
/// `(Any, Duration)` tuple, to recur after `delay`, or fails with ``Cause/Done`` carrying the
/// final output, to stop. Delays are relative durations; the step functions that sleep,
/// ``toStepWithSleep()`` and ``toStepWithMetadata()``, sleep on the fiber's clock.
public struct Schedule: Sendable {
    /// The step function of one run: an effect deciding what the schedule does after `input` at
    /// time `now`.
    public typealias Step = @Sendable (_ now: Instant, _ input: Any) throws -> Effect

    /// The step function of one run that sees each input's ``InputMetadata``.
    public typealias MetadataStep = @Sendable (_ metadata: InputMetadata) throws -> Effect

    /// A step function that reads the clock itself and sleeps for each delay: it receives an
    /// input and returns an effect that sleeps, then succeeds with what the schedule decided, or
    /// fails with ``Cause/Done`` at once.
    public typealias Pull = @Sendable (_ input: Any) throws -> Effect

    private let start: Effect

    /// A schedule whose runs each start by running `start`, which succeeds with the run's
    /// ``Step``.
    public static func fromStep(_ start: Effect) -> Schedule {
        Schedule(start: start)
    }

    /// A schedule whose runs each start by running `start`, which succeeds with a
    /// ``MetadataStep``; each input reaches it with its attempt number and timing.
    public static func fromStepWithMetadata(_ start: Effect) -> Schedule {
        fromStep(
            start.map { makeStep in
                let step = try Box(makeStep).unbox(as: MetadataStep.self)
                let tracker = MetadataTracker()
                return { now, input in try step(tracker.next(now: now, input: input)) } as Step
            }
        )
    }

    /// An effect that starts a run of this schedule and succeeds with its ``Step``.
    ///
    /// If starting the run fails, the step fails with that cause each time it is called.
    public func toStep() -> Effect {
        start.flatMap { step in .succeed(try Box(step).unbox(as: Step.self)) }
            .catchCause { cause in .succeed({ _, _ in .failCause(cause) } as Step) }
    }

    /// An effect that starts a run of this schedule and succeeds with a ``Pull`` that reads the
    /// fiber's clock, sleeps for each delay and then succeeds with the step's ``Metadata``.
    public func toStepWithMetadata() -> Effect {
        toStep()
            .flatMap { step in
                let step = try Box(step).unbox(as: Step.self)
                let tracker = MetadataTracker()
                let pull: Pull = { input in
                    let input = Box(input)
                    return Effect.currentTime.flatMap { now in
                        let now = now as! Instant
                        return try step(now, input.value).flatMap { decision in
                            let (output, delay) = try Schedule.decision(decision)
                            let metadata = Metadata(
                                tracker.next(now: now, input: input.value),
                                output: output,
                                duration: delay
                            )
                            return Effect.sleep(for: delay).as(metadata)
                        }
                    }
                }
                return .succeed(pull)
            }
    }

    /// An effect that starts a run of this schedule and succeeds with a ``Pull`` that sleeps for
    /// each delay and then succeeds with the step's output.
    public func toStepWithSleep() -> Effect {
        toStepWithMetadata()
            .map { pull in
                let pull = try Box(pull).unbox(as: Pull.self)
                return { input in try pull(input).map { ($0 as! Metadata).output } } as Pull
            }
    }

    /// The decision of a step as an `(Any, Duration)` tuple.
    static func decision(_ value: Any) throws -> (output: Any, delay: Duration) {
        guard let decision = value as? (Any, Duration) else {
            throw TypeMismatchDefect(expected: (Any, Duration).self, actual: type(of: value))
        }
        return decision
    }

    /// An effect that recurs with `output` after `delay`.
    static func recur(_ output: Any, after delay: Duration) -> Effect {
        .succeed((output, delay) as (Any, Duration))
    }
}

extension Schedule {
    /// What a step knows about an input: the input, its attempt number and its timing.
    public struct InputMetadata: Sendable {
        private let boxedInput: Box
        /// The number of inputs so far in this run, this one included: 1 at the first.
        public let attempt: Int
        /// When the run received its first input.
        public let start: Instant
        /// When the run received this input.
        public let now: Instant
        /// The time since the first input.
        public let elapsed: Duration
        /// The time since the previous input; zero at the first.
        public let elapsedSincePrevious: Duration

        init(
            input: Any,
            attempt: Int,
            start: Instant,
            now: Instant,
            previous: Instant?
        ) {
            boxedInput = Box(input)
            self.attempt = attempt
            self.start = start
            self.now = now
            elapsed = start.duration(to: now)
            elapsedSincePrevious = previous.map { $0.duration(to: now) } ?? .zero
        }

        /// The input.
        public var input: Any { boxedInput.value }
    }

    /// What a combinator knows about a step: its input's ``InputMetadata`` and the output and
    /// delay the schedule decided.
    public struct Metadata: Sendable {
        /// The input's metadata.
        public let inputMetadata: InputMetadata
        private let boxedOutput: Box
        /// The delay the schedule decided; zero when it stopped.
        public let duration: Duration

        /// Metadata of a step that decided `output` and `duration` for `inputMetadata`.
        public init(_ inputMetadata: InputMetadata, output: Any, duration: Duration) {
            self.inputMetadata = inputMetadata
            boxedOutput = Box(output)
            self.duration = duration
        }

        /// The input.
        public var input: Any { inputMetadata.input }
        /// The output the schedule decided.
        public var output: Any { boxedOutput.value }
        /// The number of inputs so far in this run, this one included.
        public var attempt: Int { inputMetadata.attempt }
        /// When the run received its first input.
        public var start: Instant { inputMetadata.start }
        /// When the run received this input.
        public var now: Instant { inputMetadata.now }
        /// The time since the first input.
        public var elapsed: Duration { inputMetadata.elapsed }
        /// The time since the previous input.
        public var elapsedSincePrevious: Duration { inputMetadata.elapsedSincePrevious }
    }

    /// The metadata of the step that led to the current repetition or retry; a ``Metadata``,
    /// whose attempt is 0 before the first step.
    ///
    /// ``Effect/repeat(_:)`` and ``Effect/retry(_:)`` provide it to each run of their effect.
    public static let currentMetadata = Reference("effect/Schedule/CurrentMetadata") {
        Metadata(
            InputMetadata(input: (), attempt: 0, start: .epoch, now: .epoch, previous: nil),
            output: (),
            duration: .zero
        )
    }
}

/// Counts the inputs of one run and times them.
final class MetadataTracker: Sendable {
    private let state = Mutex<(attempt: Int, start: Instant?, previous: Instant?)>((0, nil, nil))

    func next(now: Instant, input: Any) -> Schedule.InputMetadata {
        let (attempt, start, previous) = state.withLock { state in
            state.attempt += 1
            let start = state.start ?? now
            let previous = state.previous
            state.start = start
            state.previous = now
            return (state.attempt, start, previous)
        }
        return Schedule.InputMetadata(
            input: input,
            attempt: attempt,
            start: start,
            now: now,
            previous: previous
        )
    }
}
