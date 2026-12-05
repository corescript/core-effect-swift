import CoreEffect

// `providing` builds the layer in a new scope with the ambient memo map (shared with enclosing
// provisions) or, when `local`, a fresh one, runs the effect with the layer's services, and
// closes the scope when the effect ends. A layer that provides exactly the requirements takes
// no proof; one that provides more takes `{ $0 }`, which type-checks only when its output
// covers them. An infallible layer is disfavored so a layer failing with the effect's own
// failure wins when both apply.

extension Effectful {
    func rawProviding<Out, LayerFailure, In>(
        _ layer: Layer<Out, LayerFailure, In>,
        local: Bool
    ) -> RawEffect {
        eraseToCoreEffect().providing(layer.raw, local: local)
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Runs the effect with the services of `layer`, which provides exactly its requirements.
    public func providing<In>(
        _ layer: Layer<Requirements, Failure, In>,
        local: Bool = false
    ) -> Effect<Success, Failure, In> {
        Effect(raw: rawProviding(layer, local: local))
    }

    /// Runs the effect with the services of the infallible `layer`, which provides exactly its
    /// requirements.
    @_disfavoredOverload
    public func providing<In>(
        _ layer: Layer<Requirements, Never, In>,
        local: Bool = false
    ) -> Effect<Success, Failure, In> {
        Effect(raw: rawProviding(layer, local: local))
    }

    /// Runs the effect with the services of `layer`, whose output includes its requirements.
    ///
    /// `proof` is never called: `{ $0 }` type-checks exactly when `Out` covers `Requirements`.
    public func providing<Out, In>(
        _ layer: Layer<Out, Failure, In>,
        local: Bool = false,
        _ proof: (Out) -> Requirements
    ) -> Effect<Success, Failure, In> {
        Effect(raw: rawProviding(layer, local: local))
    }

    /// Runs the effect with the services of the infallible `layer`, whose output includes its
    /// requirements; `proof` is never called.
    @_disfavoredOverload
    public func providing<Out, In>(
        _ layer: Layer<Out, Never, In>,
        local: Bool = false,
        _ proof: (Out) -> Requirements
    ) -> Effect<Success, Failure, In> {
        Effect(raw: rawProviding(layer, local: local))
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Runs the scoped effect with the services of `layer`, which provides exactly its
    /// requirements.
    public func providing<In>(
        _ layer: Layer<Requirements, Failure, In>,
        local: Bool = false
    ) -> ScopedEffect<Success, Failure, In> {
        ScopedEffect(raw: rawProviding(layer, local: local))
    }

    /// Runs the scoped effect with the services of the infallible `layer`, which provides
    /// exactly its requirements.
    @_disfavoredOverload
    public func providing<In>(
        _ layer: Layer<Requirements, Never, In>,
        local: Bool = false
    ) -> ScopedEffect<Success, Failure, In> {
        ScopedEffect(raw: rawProviding(layer, local: local))
    }

    /// Runs the scoped effect with the services of `layer`, whose output includes its
    /// requirements; `proof` is never called.
    public func providing<Out, In>(
        _ layer: Layer<Out, Failure, In>,
        local: Bool = false,
        _ proof: (Out) -> Requirements
    ) -> ScopedEffect<Success, Failure, In> {
        ScopedEffect(raw: rawProviding(layer, local: local))
    }

    /// Runs the scoped effect with the services of the infallible `layer`, whose output
    /// includes its requirements; `proof` is never called.
    @_disfavoredOverload
    public func providing<Out, In>(
        _ layer: Layer<Out, Never, In>,
        local: Bool = false,
        _ proof: (Out) -> Requirements
    ) -> ScopedEffect<Success, Failure, In> {
        ScopedEffect(raw: rawProviding(layer, local: local))
    }
}
