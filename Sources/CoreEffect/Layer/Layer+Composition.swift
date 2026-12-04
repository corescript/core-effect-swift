extension Layer {
    /// A layer that builds every layer of `layers` concurrently and provides all their services,
    /// a later layer winning where two provide the same ID.
    ///
    /// Each member owns a scope of its own; their scopes close concurrently.
    public static func merge(_ layers: [Layer]) -> Layer {
        .memoized { memoMap, scope in
            let members = scope.forkSync(strategy: .parallel)
            let builds = layers.map { layer in
                Effect.suspend {
                    layer.build(with: memoMap, in: members.forkSync(strategy: .sequential))
                }
            }
            return Effect.all(builds, concurrency: .bounded(layers.count)).map { contexts in
                try Box(contexts).unbox(as: [Any].self).reduce(into: Context()) { merged, next in
                    merged = merged.merging(try Box(next).unbox(as: Context.self))
                }
            }
        }
    }

    /// Returns this layer with the services it needs taken from `dependency`, which builds
    /// first; the result provides only this layer's services.
    public func providing(_ dependency: Layer) -> Layer {
        .memoized { memoMap, scope in
            self.building(on: dependency, memoMap, scope) { _, built in built }
        }
    }

    /// Returns this layer with the services it needs taken from `dependency`, as
    /// ``providing(_:)`` does; the result provides the services of both, this layer's winning
    /// where both provide the same ID.
    public func providingMerge(_ dependency: Layer) -> Layer {
        .memoized { memoMap, scope in
            self.building(on: dependency, memoMap, scope) { provided, built in
                provided.merging(built)
            }
        }
    }

    /// Builds `dependency`, then this layer with its services, and succeeds with what `combine`
    /// makes of both contexts.
    private func building(
        on dependency: Layer,
        _ memoMap: MemoMap,
        _ scope: Scope,
        _ combine: @escaping @Sendable (_ provided: Context, _ built: Context) -> Context
    ) -> Effect {
        dependency.build(with: memoMap, in: scope).flatMap { provided in
            let provided = try Box(provided).unbox(as: Context.self)
            return self.build(with: memoMap, in: scope)
                .providingContext(provided)
                .map { built in combine(provided, try Box(built).unbox(as: Context.self)) }
        }
    }

    /// A layer that builds `layer` with a memo map of its own, so that it and the layers it
    /// depends on build anew wherever it is used instead of being shared.
    public static func fresh(_ layer: Layer) -> Layer {
        Layer(sharing: .direct) { _, scope in layer.build(with: MemoMap(), in: scope) }
    }

    /// A layer that builds this layer, then the layer `next` returns for its services, and
    /// provides the services of the second; not memoized.
    public func flatMap(_ next: @escaping @Sendable (Context) throws -> Layer) -> Layer {
        Layer(sharing: .scoped) { memoMap, scope in
            self.build(with: memoMap, in: scope).flatMap { context in
                try next(try Box(context).unbox(as: Context.self)).build(with: memoMap, in: scope)
            }
        }
    }
}
