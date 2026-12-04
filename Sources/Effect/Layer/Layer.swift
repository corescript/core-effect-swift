import CoreEffect

/// A recipe for services: built in a scope, it provides the services `Out` names, may fail with
/// `Failure`, and needs the services `In`.
///
/// Layers are shared by identity, as in Effect 4: within one build, a layer value is built once
/// however many dependents use it, and the resources it acquired are released when the scope
/// that built it closes. `Out` and `In` are phantoms the compiler checks; the layer wraps the
/// erased `CoreEffect.Layer` that builds it.
public struct Layer<Out, Failure: Error, In>: Sendable {
    let raw: RawLayer

    /// A layer that provides `value` as the service `key` names.
    public static func succeed<Key: ServiceKey>(_ key: Key.Type, _ value: Key.Service) -> Layer
    where Out == Key.Requirement, Failure == Never, In == NoRequirements {
        Layer(raw: .succeed(Key.id, erasedValue(value, for: key)))
    }

    /// A layer that runs `make` and provides the service it succeeds with under `key`.
    public static func effect<Key: ServiceKey>(
        _ key: Key.Type,
        _ make: Effect<Key.Service, Failure, In>
    ) -> Layer where Out == Key.Requirement {
        Layer(raw: .effect(Key.id, erasingService(make.raw, for: key)))
    }

    /// A layer that runs the scoped `make` in the layer's scope and provides the service it
    /// succeeds with under `key`; the resources `make` acquires are released when the scope
    /// that built the layer closes.
    public static func effect<Key: ServiceKey>(
        _ key: Key.Type,
        _ make: ScopedEffect<Key.Service, Failure, In>
    ) -> Layer where Out == Key.Requirement {
        Layer(raw: .effect(Key.id, erasingService(make.raw, for: key)))
    }

    /// Returns the layer as one that needs `NewIn`, which must include its own requirements.
    ///
    /// `proof` is never called: `{ $0 }` type-checks exactly when `NewIn` lists every protocol
    /// `In` does, as for ``Effectful/widen(_:)``. Use it to merge a layer that needs nothing
    /// with layers that need services.
    public func widen<NewIn>(_ proof: (NewIn) -> In) -> Layer<Out, Failure, NewIn> {
        Layer<Out, Failure, NewIn>(raw: raw)
    }

    /// Returns the layer, which cannot fail, as one that fails with `NewFailure`, so it merges
    /// with layers that can.
    public func widenFailure<NewFailure: Error>(
        to type: NewFailure.Type = NewFailure.self
    ) -> Layer<Out, NewFailure, In> where Failure == Never {
        Layer<Out, NewFailure, In>(raw: raw)
    }

    private static func erasingService<Key: ServiceKey>(_ make: RawEffect, for key: Key.Type)
        -> RawEffect
    {
        guard key is any ErasedValueBridging.Type else { return make }
        return make.map { erasedValue($0, for: key) }
    }
}
