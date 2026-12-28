public import CoreEffect

/// The requirements of an effect that needs no services.
///
/// Requirements are contravariant protocol compositions such as
/// `any ProvidesCartStore & ProvidesLogger`; `Any` is the composition of no protocols, which every
/// other composition converts to.
public typealias NoRequirements = Any

/// Whether an effect runs in a scope it adds finalizers to: ``Unscoped`` or ``Scoped``.
public protocol EffectScope: Sendable {}

/// The scope kind of an effect that needs no scope, such as ``Effect``.
public enum Unscoped: EffectScope {}

/// The scope kind of an effect that adds finalizers to the scope it runs in, such as
/// ``ScopedEffect``.
public enum Scoped: EffectScope {}

/// A lazy computation producing `Success`, failing with `Failure`, and requiring `Requirements`.
///
/// ``Effect`` (`ScopeKind == Unscoped`), ``ScopedEffect`` (`ScopeKind == Scoped`) and your own
/// effect types conform, and all of them share the combinator surface (`map`, `flatMap`,
/// `catch`, `ensuring`, `providingService`, …) through extensions constrained on `ScopeKind`, so
/// chaining a scoped effect stays scoped.
///
/// To define an effect type of your own, describe it with ``body``, the way a SwiftUI view
/// describes itself with its body. Swift infers the four associated types from it:
///
/// ```swift
/// struct LoadCart: Effectful {
///     let id: String
///
///     var body: Effect<Cart, LoadCartError, any ProvidesCartStore> {
///         #effect {
///             let store = #yield(CartStore.self)
///             return #yield(store.find(id: id))
///         }
///     }
/// }
///
/// let total = LoadCart(id: "42").map(\.total)
/// ```
///
/// A body that is a ``ScopedEffect`` makes the type scoped. The default
/// `eraseToCoreEffect()` erases the body; ``Effect`` and ``ScopedEffect`` erase themselves.
public protocol Effectful<Success, Failure, Requirements>: Sendable {
    /// The value the effect succeeds with.
    associatedtype Success
    /// The typed error the effect fails with; `Never` when it cannot fail.
    associatedtype Failure: Error
    /// The services the effect needs, as a composition of `Provides…` protocols.
    associatedtype Requirements
    /// Whether the effect needs a scope: ``Unscoped`` or ``Scoped``.
    associatedtype ScopeKind: EffectScope = Unscoped
    /// The effect this one is described by.
    associatedtype Body: Effectful
    where
        Body.Success == Success, Body.Failure == Failure, Body.Requirements == Requirements,
        Body.ScopeKind == ScopeKind

    /// The effect this one runs.
    var body: Body { get }

    /// The erased `CoreEffect` effect this effect runs as.
    func eraseToCoreEffect() -> CoreEffect.Effect
}

extension Effectful {
    /// Erases ``Effectful/body``.
    public func eraseToCoreEffect() -> CoreEffect.Effect {
        body.eraseToCoreEffect()
    }
}

/// An effect that cannot fail and needs no services.
public typealias PureEffect<Success> = Effect<Success, Never, NoRequirements>

/// An effect that needs no services.
public typealias IOEffect<Success, Failure: Error> = Effect<Success, Failure, NoRequirements>
