/// A recipe for services: built in a scope with a memo map, it produces a ``Context`` fragment
/// keyed by service IDs, and the scope owns the resources the build acquires.
///
/// Layers are shared by identity, as in Effect. Within one ``MemoMap`` a memoized layer builds
/// once however many dependents in the graph use it; concurrent requests wait for that one build
/// and share its outcome; and its resources stay alive until the scope of its last user closes.
/// The layers that build something are memoized: ``sync(_:_:)``, ``effect(_:_:)``,
/// ``discarding(_:)``, ``suspend(_:)``, ``merge(_:)``, ``providing(_:)``, ``providingMerge(_:)``,
/// ``retry(_:)`` and ``memoized(build:)``. Wrappers such as ``catch(_:)`` and ``tap(_:)`` share
/// through the layer they wrap, and ``fresh(_:)`` opts a layer out of sharing.
public final class Layer: Sendable {
    typealias Recipe = @Sendable (MemoMap, Scope) throws -> Effect

    /// How a build relates to the scope it is given and to the memo map.
    enum Sharing {
        /// The recipe runs in the scope it is given.
        case direct
        /// The recipe runs in a scope forked from the one given, closed at once if it fails.
        case scoped
        /// As `scoped`, and the build is shared through the memo map.
        case memoized
    }

    let sharing: Sharing
    let recipe: Recipe

    init(sharing: Sharing, recipe: @escaping Recipe) {
        self.sharing = sharing
        self.recipe = recipe
    }

    /// Creates a layer that `build` makes, given the memo map to build its dependencies with and a
    /// scope of its own; the effect it returns succeeds with the layer's ``Context``.
    ///
    /// The layer is not memoized: every use runs `build`. The scope is forked from the one the
    /// layer is built in, and closed at once if the build fails.
    public convenience init(build: @escaping @Sendable (MemoMap, Scope) throws -> Effect) {
        self.init(sharing: .scoped, recipe: build)
    }

    /// Returns a memoized layer that `build` makes, as ``init(build:)`` describes.
    public static func memoized(build: @escaping @Sendable (MemoMap, Scope) throws -> Effect)
        -> Layer
    {
        Layer(sharing: .memoized, recipe: build)
    }

    /// An effect that builds the layer with `memoMap`, its resources owned by `scope`, and
    /// succeeds with its ``Context``.
    ///
    /// This is how a layer made with ``init(build:)`` builds the layers it depends on. To build
    /// a layer graph from the outside, use ``build(_:)`` or ``build(_:in:memoMap:)``, which also
    /// make `memoMap` current for nested builds.
    public func build(with memoMap: MemoMap, in scope: Scope) -> Effect {
        switch sharing {
        case .direct:
            return .suspend { try self.recipe(memoMap, scope) }
        case .scoped:
            return Layer.inFork(of: scope) { try self.recipe(memoMap, $0) }
        case .memoized:
            return Layer.inFork(of: scope) { memoMap.build(self, in: $0, self.recipe) }
        }
    }

    /// The layer's recipe without memoization, so that each build runs it anew.
    var unshared: Layer {
        guard sharing == .memoized else { return self }
        return Layer(sharing: .scoped, recipe: recipe)
    }

    private static func inFork(
        of scope: Scope,
        _ build: @escaping @Sendable (Scope) throws -> Effect
    ) -> Effect {
        .suspend {
            let layerScope = scope.forkSync(strategy: .sequential)
            return Effect.suspend { try build(layerScope) }
                .onExit { exit in exit.isFailure ? layerScope.close(exit) : .void }
        }
    }
}

extension Effect {
    /// Runs this effect with the services of `layer`, built in a new scope that closes with the
    /// effect's exit.
    ///
    /// The layer is built with a fork of the current memo map, so layers that enclosing
    /// provisions already built are reused, or with a memo map of its own when `local` is true.
    public func providing(_ layer: Layer, local: Bool = false) -> Effect {
        let body = self
        return .suspend {
            let scope = Scope()
            return Layer.build(layer, in: scope, memoMap: local ? MemoMap() : nil)
                .flatMap { context in
                    body.providingContext(try Box(context).unbox(as: Context.self))
                }
                .onExit { exit in scope.close(exit) }
        }
    }
}
