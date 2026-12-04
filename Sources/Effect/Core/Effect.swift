public import CoreEffect

/// A lazy, immutable description of a computation that succeeds with `Success`, fails with
/// `Failure`, and needs the services `Requirements`.
///
/// An effect runs nothing until it is run, by ``Effect/run(_:)``, a fiber, or another effect.
/// It wraps the erased `CoreEffect.Effect` that runs it, and adds only types: every runtime
/// semantic lives in `CoreEffect`, and `Requirements` is a phantom checked by the compiler and
/// stored nowhere.
public struct Effect<Success, Failure: Error, Requirements>: Effectful {
    /// An effect needs no scope.
    public typealias ScopeKind = Unscoped

    @usableFromInline let raw: CoreEffect.Effect

    /// Wraps an erased effect whose values, failures and requirements the caller vouches for.
    @usableFromInline init(raw: CoreEffect.Effect) {
        self.raw = raw
    }

    /// The effect itself.
    public var body: Self { self }

    /// The erased effect this effect runs as.
    public func eraseToCoreEffect() -> CoreEffect.Effect {
        raw
    }
}
