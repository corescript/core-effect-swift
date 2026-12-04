public import CoreEffect

/// An effect that adds finalizers to the scope it runs in, such as an acquired resource's
/// release.
///
/// A scoped effect runs only inside a scope: ``Effect/scoped(_:)`` (or `#scoped`) opens one,
/// runs the effect in it and closes it when the effect ends, which runs the finalizers and turns
/// the scoped effect into an ``Effect``. Every combinator on a scoped effect returns a scoped
/// effect, so no chain can drop the scope by accident. The scope is orthogonal to
/// `Requirements`.
public struct ScopedEffect<Success, Failure: Error, Requirements>: Effectful {
    /// A scoped effect needs a scope.
    public typealias ScopeKind = Scoped

    @usableFromInline let raw: CoreEffect.Effect

    /// Wraps an erased effect whose values, failures and requirements the caller vouches for.
    @usableFromInline init(raw: CoreEffect.Effect) {
        self.raw = raw
    }

    /// Lifts an effect that needs no scope into a scoped one.
    public init(_ effect: Effect<Success, Failure, Requirements>) {
        raw = effect.raw
    }

    /// The scoped effect itself.
    public var body: Self { self }

    /// The erased effect this effect runs as; it expects the current scope in its context.
    public func eraseToCoreEffect() -> CoreEffect.Effect {
        raw
    }
}
