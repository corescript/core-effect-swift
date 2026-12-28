extension Layer {
    /// An effect that builds `layer` with its resources in the current scope, and succeeds with
    /// its ``Context``; dies with a ``MissingServiceDefect`` outside a scope.
    ///
    /// The build uses a fork of the current memo map, or a new memo map when none is current.
    public static func build(_ layer: Layer) -> Effect {
        .withScope { scope, loop in
            building(layer, MemoMap.forkingCurrent(in: loop.context), scope)
        }
    }

    /// An effect that builds `layer` with its resources in `scope`, and succeeds with its
    /// ``Context``.
    ///
    /// The build uses `memoMap`, or when it is `nil`, a fork of the current memo map or a new one.
    /// The memo map is current while the layer builds, and the context the build succeeds with
    /// carries it, so that effects given these services fork it for the layers they provide.
    public static func build(_ layer: Layer, in scope: Scope, memoMap: MemoMap? = nil) -> Effect {
        guard let memoMap else {
            return Effect(
                .withLoop { loop in
                    building(layer, MemoMap.forkingCurrent(in: loop.context), scope)
                }
            )
        }
        return building(layer, memoMap, scope)
    }

    private static func building(_ layer: Layer, _ memoMap: MemoMap, _ scope: Scope) -> Effect {
        layer.build(with: memoMap, in: scope)
            .map { context in
                try Box(context).unbox(as: Context.self)
                    .adding(References.currentMemoMap, memoMap)
            }
            .locally(References.currentMemoMap, memoMap)
    }

    /// An effect that builds `layer` in a scope of its own and never ends, keeping the layer's
    /// resources alive until the effect is interrupted.
    public static func launch(_ layer: Layer) -> Effect {
        .scoped(build(layer).andThen(.never))
    }
}
