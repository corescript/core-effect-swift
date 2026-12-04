import Synchronization

/// A lazy, immutable description of a computation that can succeed, fail or wait.
///
/// Building an effect runs nothing. Running one starts a ``Fiber`` that interprets it: pure steps
/// run in a synchronous, stack-safe loop, and only real suspensions (``callback(_:)``,
/// ``async(_:)``, ``yieldNow`` and the periodic yield) give up the thread. Values travel as `Any`,
/// because the code that builds erased effects, CoreScript's compiled TypeScript or the typed
/// `Effect` module, has already checked their types; the typed module asserts them again where
/// erased values meet typed Swift.
///
/// Closures passed to effect operations may throw. A thrown error is a defect, as an exception is
/// in Effect, except in ``try(_:)``, where it is a typed failure.
public struct Effect: Sendable {
    var node: EffectNode

    init(_ primitive: Primitive, child: Effect? = nil) {
        node = EffectNode(primitive, child: child)
    }
}

/// One instruction of an effect description.
///
/// A composite instruction keeps the effect it wraps in its node's `child`, never in the enum, so
/// that releasing a deeply nested description is iterative (see `EffectNode.deinit`).
enum Primitive: Sendable {
    case succeed(Box)
    case failCause(Cause)
    case sync(@Sendable () throws -> Any)
    case attempt(@Sendable () throws -> Any)
    case suspend(@Sendable () throws -> Effect)
    case withLoop(@Sendable (FiberLoop) throws -> Effect)
    case context
    case callback(@Sendable (@escaping @Sendable (Effect) -> Void) throws -> Effect?)
    /// A callback whose registration receives the wait itself, so a primitive can claim it.
    case claimableCallback(@Sendable (Waker) throws -> Effect?)
    case yieldNow
    case generator(@Sendable () throws -> any Generator<Effect, Any, Any>)
    case uninterruptibleMask(@Sendable (@escaping @Sendable (Effect) -> Effect) throws -> Effect)
    case flatMap(@Sendable (Any) throws -> Effect)
    case map(@Sendable (Any) throws -> Any)
    case fold(
        onFailure: @Sendable (Cause) throws -> Effect,
        onSuccess: @Sendable (Any) throws -> Effect
    )
    case catchCause(@Sendable (Cause) throws -> Effect)
    case exit
    case onExit(@Sendable (Exit) throws -> Effect, keepsInterruptibility: Bool)
    case interruptibility(Bool)
    case updateContext(@Sendable (Context) throws -> Context)
}

final class EffectNode: Sendable {
    let primitive: Primitive
    private let link: Mutex<Effect?>

    init(_ primitive: Primitive, child: Effect?) {
        self.primitive = primitive
        link = Mutex(child)
    }

    /// The effect a composite instruction wraps.
    var child: Effect {
        link.withLock { child in
            guard let child else { preconditionFailure("\(primitive) has no child effect") }
            return child
        }
    }

    // Releasing `link` normally would release a chain of a million `flatMap`s recursively and
    // overflow the stack. Instead each node detaches the child of the next uniquely owned node
    // before dropping it, so the chain unwinds in this loop.
    deinit {
        guard var next = link.withLock({ $0.take() }) else { return }
        while isKnownUniquelyReferenced(&next.node),
            let child = next.node.link.withLock({ $0.take() })
        {
            next = child
        }
    }
}

extension Box {
    static let void = Box(())
}
