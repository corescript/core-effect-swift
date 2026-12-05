import CoreEffect

/// A recurrence policy, as Effect 4's `Schedule`: after each input it decides whether to recur,
/// after what delay, and with what output.
///
/// - `Output` is what the schedule outputs at each step; `repeat(_:)` succeeds with
///   the last one.
/// - `Input` is what the schedule is fed: the value of each run for `repeat(_:)`,
///   the error of each failure for `retry(_:)`.
/// - `Failure` and `Requirements` are those of the effects the schedule itself runs, such as a
///   ``tap(_:)`` callback's.
///
/// A schedule is a description: each use starts a fresh *run* with its own state, counting
/// attempts from one and measuring elapsed time from the first input on the fiber's clock.
/// Delays are relative durations, slept on the fiber's clock.
///
/// The constructors accept any `Input`, as Effect's accept `unknown`. Written inline, a schedule
/// takes its input from where it is used, as in `fetch.retry(.exponential(base: .seconds(1)))`;
/// a schedule stored on its own names it, as in
/// `let backoff: Schedule<Duration, FetchError, Never, NoRequirements> = .exponential(base:
/// .seconds(1))`, or comes from a function generic over it.
public struct Schedule<Output, Input, Failure: Error, Requirements>: Sendable {
    let raw: CoreEffect.Schedule
}

extension Schedule {
    /// What a combinator knows about a step: its input, the output and delay the schedule
    /// decided, and the run's progress.
    public struct Metadata {
        /// The input of this step.
        public let input: Input
        /// The output the schedule decided.
        public let output: Output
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
        /// The delay the schedule decided; zero when it stopped.
        public let duration: Duration

        init(raw: CoreEffect.Schedule.Metadata) throws(TypeMismatchDefect) {
            input = try unboxInput(raw.input, as: Input.self)
            output = try unbox(raw.output, as: Output.self)
            attempt = raw.attempt
            start = Instant(raw: raw.start)
            now = Instant(raw: raw.now)
            elapsed = raw.elapsed
            elapsedSincePrevious = raw.elapsedSincePrevious
            duration = raw.duration
        }
    }
}

extension Schedule.Metadata: Sendable where Input: Sendable, Output: Sendable {}

/// The typed input the erased `value` stands for: the value itself, or, for the failures
/// `retry(_:)` feeds a schedule, the typed failure an erased one stands for, read as every typed
/// failure is, so that an erased `Done` reaches a schedule over `any Error` as a typed ``Done``.
func unboxInput<Input>(_ value: Any, as type: Input.Type) throws(TypeMismatchDefect) -> Input {
    if let failureType = Input.self as? any Error.Type,
        let input = typedFailure(value, as: failureType) as? Input
    {
        return input
    }
    if let input = value as? Input { return input }
    if let bridging = Input.self as? any ErasedFailureBridging.Type,
        let input = bridging.init(erasedFailure: value) as? Input
    {
        return input
    }
    throw TypeMismatchDefect(expected: Input.self, actual: Swift.type(of: value))
}
