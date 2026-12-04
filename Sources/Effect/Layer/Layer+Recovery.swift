import CoreEffect

// Layer recovery follows `Effectful`'s: `catch` and `orElse` see typed failures, `catchCause`
// sees every cause. The `tap…` callbacks run in the layer's scope, so a scoped callback's
// resources live as long as the layer's; the scoped overloads are disfavored so that a callback
// such as `{ _ in .void }` reads as an `Effect`.

extension Layer {
    /// Returns a layer that builds this one or, on a typed failure, the layer `handler` returns
    /// for the error.
    public func `catch`<NewFailure: Error>(
        _ handler: @escaping @Sendable (Failure) -> Layer<Out, NewFailure, In>
    ) -> Layer<Out, NewFailure, In> {
        Layer<Out, NewFailure, In>(
            raw: raw.catch { error in handler(try unboxFailure(error, as: Failure.self)).raw }
        )
    }

    /// Returns a layer that builds this one or, on any failure, defects and interruptions
    /// included, the layer `handler` returns for the cause.
    public func catchCause<NewFailure: Error>(
        _ handler: @escaping @Sendable (Cause<Failure>) -> Layer<Out, NewFailure, In>
    ) -> Layer<Out, NewFailure, In> {
        Layer<Out, NewFailure, In>(raw: raw.catchCause { cause in handler(Cause(raw: cause)).raw })
    }

    /// Returns a layer that builds this one or, on a typed failure, the layer `fallback`
    /// returns.
    public func orElse<NewFailure: Error>(
        _ fallback: @escaping @Sendable () -> Layer<Out, NewFailure, In>
    ) -> Layer<Out, NewFailure, In> {
        Layer<Out, NewFailure, In>(raw: raw.orElse { fallback().raw })
    }

    /// The layer with its typed failures turned into defects.
    public var orDie: Layer<Out, Never, In> {
        Layer<Out, Never, In>(raw: raw.orDie)
    }

    /// Returns a layer that builds this one, then runs the effect `body` makes of its services,
    /// and provides the same services; it fails if the effect fails.
    public func tap<Ignored>(
        _ body: @escaping @Sendable (Context<Out>) -> Effect<Ignored, Failure, In>
    ) -> Layer {
        Layer(raw: raw.tap { context in body(Context(raw: context)).raw })
    }

    /// Returns a layer that builds this one, then runs the scoped effect `body` makes of its
    /// services in the layer's scope, and provides the same services.
    @_disfavoredOverload
    public func tap<Ignored>(
        _ body: @escaping @Sendable (Context<Out>) -> ScopedEffect<Ignored, Failure, In>
    ) -> Layer {
        Layer(raw: raw.tap { context in body(Context(raw: context)).raw })
    }

    /// Returns a layer that builds this one and, when it fails with a typed error, runs the
    /// effect `body` makes of the error before failing with it.
    public func tapError<Ignored>(
        _ body: @escaping @Sendable (Failure) -> Effect<Ignored, Failure, In>
    ) -> Layer {
        Layer(raw: raw.tapError { error in body(try unboxFailure(error, as: Failure.self)).raw })
    }

    /// Returns a layer that builds this one and, when it fails with a typed error, runs the
    /// scoped effect `body` makes of the error in the layer's scope before failing with it.
    @_disfavoredOverload
    public func tapError<Ignored>(
        _ body: @escaping @Sendable (Failure) -> ScopedEffect<Ignored, Failure, In>
    ) -> Layer {
        Layer(raw: raw.tapError { error in body(try unboxFailure(error, as: Failure.self)).raw })
    }

    /// Returns a layer that builds this one and, when it fails, runs the effect `body` makes of
    /// the cause before failing with it.
    public func tapCause<Ignored>(
        _ body: @escaping @Sendable (Cause<Failure>) -> Effect<Ignored, Failure, In>
    ) -> Layer {
        Layer(raw: raw.tapCause { cause in body(Cause(raw: cause)).raw })
    }

    /// Returns a layer that builds this one and, when it fails, runs the scoped effect `body`
    /// makes of the cause in the layer's scope before failing with it.
    @_disfavoredOverload
    public func tapCause<Ignored>(
        _ body: @escaping @Sendable (Cause<Failure>) -> ScopedEffect<Ignored, Failure, In>
    ) -> Layer {
        Layer(raw: raw.tapCause { cause in body(Cause(raw: cause)).raw })
    }
}
