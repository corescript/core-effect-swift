import CoreEffect

extension Layer {
    /// A scoped effect that builds `layer` with its resources in the current scope and succeeds
    /// with its services.
    ///
    /// The build shares the layers that enclosing builds and provisions built, through a fork of
    /// their memo map, or uses a new memo map when there is none.
    public static func build(_ layer: Layer) -> ScopedEffect<Context<Out>, Failure, In> {
        ScopedEffect(raw: RawLayer.build(layer.raw).map(typedContext))
    }

    /// An effect that builds `layer` with its resources in `scope` and succeeds with its
    /// services.
    ///
    /// The build uses `memoMap`, so that separate builds with one memo map share the layers
    /// they build; when it is `nil`, a fork of the current memo map, or a new one.
    public static func build(
        _ layer: Layer,
        in scope: some Scope,
        memoMap: MemoMap? = nil
    ) -> Effect<Context<Out>, Failure, In> {
        let layer = layer.raw
        let memoMap = memoMap?.raw
        return Effect(
            raw: scope.rawScope
                .flatMap { scope in
                    RawLayer.build(layer, in: try unbox(scope, as: RawScope.self), memoMap: memoMap)
                }
                .map(typedContext)
        )
    }

    private static func typedContext(_ context: Any) throws -> Any {
        Context<Out>(raw: try unbox(context, as: RawContext.self))
    }
}
