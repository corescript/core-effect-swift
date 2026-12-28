/// What the run loop does next: evaluate an effect, or hand a value or cause to the stack.
enum Instruction: Sendable {
    case evaluate(Effect)
    case succeed(Box)
    case fail(Cause)

    init(_ exit: Exit) {
        switch exit {
        case .success(let value): self = .succeed(value)
        case .failure(let cause): self = .fail(cause)
        }
    }
}

/// Where a run of the loop stopped.
enum Outcome: Sendable {
    /// The fiber's effect finished, its children included.
    case done(Exit)
    /// The fiber waits on this suspension.
    case suspended(Suspension)
    /// The fiber gives up its thread, then continues with this instruction.
    case yielded(Instruction)
}

/// A continuation on a fiber's explicit stack.
enum Frame {
    /// Continue with the effect built from the value (`flatMap`).
    case flatMap(@Sendable (Any) throws -> Effect)
    /// Continue with the transformed value (`map`).
    case map(@Sendable (Any) throws -> Any)
    /// Continue with one of two effects, on failure or success (`foldCause`).
    case fold(
        onFailure: @Sendable (Cause) throws -> Effect,
        onSuccess: @Sendable (Any) throws -> Effect
    )
    /// Recover from a failure (`catchCause`).
    case catchCause(@Sendable (Cause) throws -> Effect)
    /// Turn the outcome into an `Exit` value (`exit`).
    case reifyExit
    /// Run a finalizer with the outcome (`onExit`).
    case onExit(@Sendable (Exit) throws -> Effect, keepsInterruptibility: Bool)
    /// After a finalizer, end with the outcome it ran for, combined with its own failure.
    case afterFinalizer(Exit)
    /// Leave an interruptibility region, restoring this interruptibility.
    case setInterruptible(Bool)
    /// Leave a context region, restoring this context.
    case restoreContext(Context)
    /// Run this effect if the fiber is interrupted while suspended (a callback's canceller).
    case canceller(Effect)
    /// Resume the generator with the value of the effect it yielded.
    case generator(GeneratorRun)
    /// Keep unwinding the generator's `finally` blocks, then fail with the cause.
    case generatorUnwind(GeneratorRun, Cause)

    /// Whether interruption that skips this frame skips a recovery the failure was meant for,
    /// in which case the failure is dropped from the interruption's cause, as in Effect.
    var isRecovery: Bool {
        switch self {
        case .fold, .catchCause, .reifyExit, .onExit, .afterFinalizer: true
        default: false
        }
    }
}

/// A generator being driven by a fiber; mutated only by that fiber's run loop.
final class GeneratorRun {
    var generator: any Generator<Effect, Any, Any>

    init(_ generator: any Generator<Effect, Any, Any>) {
        self.generator = generator
    }
}
