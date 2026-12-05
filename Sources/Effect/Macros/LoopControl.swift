import Synchronization

/// What a lowered loop body ends with: the next iteration, leaving the loop, or leaving the
/// enclosing scope with a value.
///
/// Code that `EffectMacros` generates uses it; it is not API to write by hand. A `return`
/// nested in loops and regions wraps once per scope it leaves: `.some(.return(value))`. A
/// labeled `break outer` from an inner loop is `.return(.break)`.
public enum __LoopControl<Result> {
    /// Runs the next iteration.
    case `continue`
    /// Leaves the loop and runs the statements after it.
    case `break`
    /// Leaves the enclosing scope with `Result`.
    case `return`(Result)
}

extension __LoopControl: Sendable where Result: Sendable {}

/// A block's local `var` that statements after a `#yield` use, which `@Sendable` continuations
/// cannot capture as a `var`.
///
/// Code that `EffectMacros` generates uses it; it is not API to write by hand. Each run of a
/// block creates its own box and only that run's continuations, on one fiber, use it, so the
/// lock is never contended. A box created empty holds a `let` initialized later; Swift's
/// definite-initialization check on the original code guarantees it is set before it is read.
public final class __FiberBox<Value: Sendable>: Sendable {
    private let storage: Mutex<Value?>

    /// A box holding `value`.
    public init(_ value: Value) {
        storage = Mutex(value)
    }

    /// A box to be set before it is read.
    public init() {
        storage = Mutex(nil)
    }

    /// The boxed value.
    public var value: Value {
        get {
            guard let value = storage.withLock({ $0 }) else {
                preconditionFailure("An effect block read a variable before setting it.")
            }
            return value
        }
        set {
            storage.withLock { $0 = newValue }
        }
    }
}
