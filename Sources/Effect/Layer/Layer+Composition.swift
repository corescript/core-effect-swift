import CoreEffect

// `providing(_:)` wires layers vertically: the dependency builds first and its services satisfy
// this layer's `In`; the result provides only this layer's services and needs what the
// dependency needs. A dependency that provides exactly `In` takes no proof; one that provides
// more takes `{ $0 }`, which type-checks only when its output covers `In`. An infallible
// dependency is disfavored so one failing with this layer's own failure wins when both apply.

extension Layer {
    /// Returns the layer with the services it needs taken from `dependency`, which provides
    /// exactly them and builds first.
    public func providing<DependencyIn>(
        _ dependency: Layer<In, Failure, DependencyIn>
    ) -> Layer<Out, Failure, DependencyIn> {
        Layer<Out, Failure, DependencyIn>(raw: raw.providing(dependency.raw))
    }

    /// Returns the layer with the services it needs taken from the infallible `dependency`,
    /// which provides exactly them and builds first.
    @_disfavoredOverload
    public func providing<DependencyIn>(
        _ dependency: Layer<In, Never, DependencyIn>
    ) -> Layer<Out, Failure, DependencyIn> {
        Layer<Out, Failure, DependencyIn>(raw: raw.providing(dependency.raw))
    }

    /// Returns the layer with the services it needs taken from `dependency`, whose output
    /// includes them; the result provides only this layer's services.
    ///
    /// `proof` is never called: `{ $0 }` type-checks exactly when `DependencyOut` covers `In`.
    public func providing<DependencyOut, DependencyIn>(
        _ dependency: Layer<DependencyOut, Failure, DependencyIn>,
        _ proof: (DependencyOut) -> In
    ) -> Layer<Out, Failure, DependencyIn> {
        Layer<Out, Failure, DependencyIn>(raw: raw.providing(dependency.raw))
    }

    /// Returns the layer with the services it needs taken from the infallible `dependency`,
    /// whose output includes them; `proof` is never called.
    @_disfavoredOverload
    public func providing<DependencyOut, DependencyIn>(
        _ dependency: Layer<DependencyOut, Never, DependencyIn>,
        _ proof: (DependencyOut) -> In
    ) -> Layer<Out, Failure, DependencyIn> {
        Layer<Out, Failure, DependencyIn>(raw: raw.providing(dependency.raw))
    }

    /// A layer that builds `layer` with a memo map of its own, so that it and the layers it
    /// depends on build anew wherever it is used instead of being shared.
    public static func fresh(_ layer: Layer) -> Layer {
        Layer(raw: .fresh(layer.raw))
    }
}
