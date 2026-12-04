import CoreEffect

/// A cell completed once, with an exit that every fiber waiting on it then receives.
public final class Deferred<Value: Sendable, Failure: Error>: Sendable {
    let raw: CoreEffect.Deferred

    /// Creates an uncompleted cell.
    public init() {
        raw = CoreEffect.Deferred()
    }

    /// An effect that creates an uncompleted cell.
    public static func make() -> Effect<Deferred, Never, NoRequirements> {
        .sync { Deferred() }
    }

    /// An effect that waits until the cell is completed, then ends as its completion does.
    ///
    /// The wait is interruptible; an interrupted waiter is removed from the cell.
    public var awaitValue: Effect<Value, Failure, NoRequirements> {
        Effect(raw: raw.awaitValue.map { try unbox($0, as: Value.self) })
    }

    /// An effect that succeeds with the cell's exit, or `nil` while it is uncompleted.
    ///
    /// A cell completed with ``completeWith(_:)`` has no exit until that effect is run; polling
    /// it runs the effect.
    public var poll: Effect<Exit<Value, Failure>?, Never, NoRequirements> {
        Effect(
            raw: .suspend { [raw] in
                guard let completion = raw.pollSync() else {
                    return .succeed(Exit<Value, Failure>?.none as Any)
                }
                return completion.exit.map { exit in
                    Exit<Value, Failure>?.some(Exit(raw: try unbox(exit, as: RawExit.self))) as Any
                }
            }
        )
    }

    /// An effect that succeeds with whether the cell is completed.
    public var isDone: Effect<Bool, Never, NoRequirements> {
        typed(raw.isDone, as: Bool.self)
    }

    /// Completes the cell with `exit` at once; returns `false` if it was already completed.
    public func completeSync(with exit: Exit<Value, Failure>) -> Bool {
        raw.completeSync(with: exit.raw)
    }

    /// An effect that completes the cell with `exit` and succeeds with whether this completed it.
    public func complete(with exit: Exit<Value, Failure>) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.complete(with: exit.raw), as: Bool.self)
    }

    /// An effect that runs `effect` and completes the cell with its exit, even if interrupted
    /// meanwhile; succeeds with `false` without running it if the cell is already completed.
    public func complete<Requirements>(
        running effect: Effect<Value, Failure, Requirements>
    ) -> Effect<Bool, Never, Requirements> {
        Effect(raw: raw.complete(running: effect.raw).map { try unbox($0, as: Bool.self) })
    }

    /// An effect that completes the cell with `effect`, which each waiter then runs, and succeeds
    /// with whether this completed it.
    public func completeWith(
        _ effect: Effect<Value, Failure, NoRequirements>
    ) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.completeWith(effect.raw), as: Bool.self)
    }

    /// An effect that completes the cell with the value `value`.
    public func succeed(_ value: Value) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.succeed(value), as: Bool.self)
    }

    /// An effect that completes the cell with the typed failure `error`.
    public func fail(_ error: Failure) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.fail(error), as: Bool.self)
    }

    /// An effect that completes the cell with a failure for `cause`.
    public func failCause(_ cause: Cause<Failure>) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.failCause(cause.raw), as: Bool.self)
    }

    /// An effect that completes the cell with the defect `defect`.
    public func die(_ defect: any Error) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.die(erasedDefect(defect)), as: Bool.self)
    }

    /// An effect that completes the cell with an interruption by the current fiber.
    public var interrupt: Effect<Bool, Never, NoRequirements> {
        typed(raw.interrupt, as: Bool.self)
    }

    /// An effect that completes the cell with an interruption by the fiber with ID `fiberID`, or
    /// by Swift task cancellation when `nil`.
    public func interrupt(as fiberID: Int?) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.interrupt(as: fiberID), as: Bool.self)
    }
}
