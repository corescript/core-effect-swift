// swift-format-ignore-file: AlwaysUseLowerCamelCase

import CoreEffect

// What `@Layer`, `#mergeLayers`, `#provideService` and `#provide` expand to. Requirements are
// phantoms: no proof closure is ever called and no witness is ever built. Each proof only has to
// type-check, and it can only build the required type from witnesses of real layers or
// services, which is what makes the result unforgeable.

extension Layer {
    /// Merges `layers` into one that builds them all, concurrently as Effect 4 merges, and
    /// provides the union of their services; `proof` shows that `Out` is built from their
    /// outputs. `@Layer` and `#mergeLayers` expand to it.
    public static func __merge<each LayerOut>(
        _ layers: repeat Layer<each LayerOut, Failure, In>,
        proof: (repeat each LayerOut) -> Out
    ) -> Layer<Out, Failure, In> {
        var raws: [RawLayer] = []
        for layer in repeat each layers { raws.append(layer.raw) }
        return Layer(raw: .merge(raws))
    }
}

extension Effect {
    /// `effect.providingService(key, value)`, leaving `Remaining`; `#provideService` expands to
    /// it. `proof` builds the effect's requirements from the provided service's witness and the
    /// remaining requirements.
    public static func __provideService<Key: ServiceKey, Remaining>(
        _ key: Key.Type,
        _ value: Key.Service,
        to effect: Effect,
        proof: (ServiceWitness<Key>, Remaining) -> Requirements
    ) -> Effect<Success, Failure, Remaining> {
        Effect<Success, Failure, Remaining>(raw: effect.rawProvidingService(key, value))
    }

    /// `effect.providing(layer)`; `#provide` expands to it. `proof` shows that the layer's
    /// output covers the effect's requirements.
    public static func __provide<Out, In>(
        _ layer: Layer<Out, Failure, In>,
        to effect: Effect,
        proof: (Out) -> Requirements
    ) -> Effect<Success, Failure, In> {
        Effect<Success, Failure, In>(raw: effect.rawProviding(layer, local: false))
    }

    /// `effect.providing(layer)` for an infallible layer.
    @_disfavoredOverload
    public static func __provide<Out, In>(
        _ layer: Layer<Out, Never, In>,
        to effect: Effect,
        proof: (Out) -> Requirements
    ) -> Effect<Success, Failure, In> {
        Effect<Success, Failure, In>(raw: effect.rawProviding(layer, local: false))
    }

    /// `effect.providing(layer)`, leaving `Remaining`, which must also cover the layer's own
    /// requirements (`input`); `proof` builds the effect's requirements from the layer's output
    /// and the remaining requirements.
    public static func __provide<Out, In, Remaining>(
        _ layer: Layer<Out, Failure, In>,
        to effect: Effect,
        input: (Remaining) -> In,
        proof: (Out, Remaining) -> Requirements
    ) -> Effect<Success, Failure, Remaining> {
        Effect<Success, Failure, Remaining>(raw: effect.rawProviding(layer, local: false))
    }

    /// The partial `effect.providing(layer)` for an infallible layer.
    @_disfavoredOverload
    public static func __provide<Out, In, Remaining>(
        _ layer: Layer<Out, Never, In>,
        to effect: Effect,
        input: (Remaining) -> In,
        proof: (Out, Remaining) -> Requirements
    ) -> Effect<Success, Failure, Remaining> {
        Effect<Success, Failure, Remaining>(raw: effect.rawProviding(layer, local: false))
    }
}
