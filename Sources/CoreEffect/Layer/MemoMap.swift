import Synchronization

/// The layers built so far for one layer graph, so each memoized layer builds once.
///
/// A memoized layer is keyed by its identity. The first request builds it in a scope of the
/// memo map's own; every request, concurrent ones included, waits for that one build and shares
/// its outcome, success or failure, and counts as one user of it by adding a release to its own
/// scope. The layer's scope closes, releasing its resources, when the last of those scopes does.
///
/// A forked memo map reuses what its ancestors built, except the layers it was forked fresh for,
/// and records what it builds itself only in its own entries.
public final class MemoMap: Sendable {
    private struct Entry {
        let build: SharedBuild
        var users: Int
    }

    private enum Lookup {
        /// An effect that waits for a build this map or an ancestor already started.
        case shared(Effect)
        /// The candidate is published; the requester builds it in the candidate's scope.
        case owner(SharedBuild)
        /// The requester's scope is closed, so it cannot share a build; it builds in that scope.
        case unshared
    }

    private let parent: MemoMap?
    private let fresh: Set<ObjectIdentifier>
    // Holds the fresh layers so that no other layer can reuse their identities.
    private let freshLayers: [Layer]
    private let entries = Mutex<[ObjectIdentifier: Entry]>([:])

    /// Creates an empty memo map.
    public init() {
        parent = nil
        fresh = []
        freshLayers = []
    }

    private init(parent: MemoMap, fresh freshLayers: [Layer]) {
        self.parent = parent
        fresh = Set(freshLayers.map(ObjectIdentifier.init))
        self.freshLayers = freshLayers
    }

    /// An effect that creates an empty memo map.
    public static func make() -> Effect {
        .sync { MemoMap() }
    }

    /// Returns a memo map that reuses the builds of this one, except those of `fresh`, and keeps
    /// its own builds to itself.
    public func forkSync(fresh: [Layer] = []) -> MemoMap {
        MemoMap(parent: self, fresh: fresh)
    }

    /// An effect that forks the memo map as ``forkSync(fresh:)`` does.
    public func fork(fresh: [Layer] = []) -> Effect {
        .sync { self.forkSync(fresh: fresh) }
    }

    /// The effect that waits for the build of `layer` this memo map or an ancestor already holds,
    /// or `nil` when none does.
    ///
    /// Finding the build counts `scope` as one of its users at once, whether or not the effect
    /// ever runs: the build's resources stay alive at least until `scope` closes.
    public func existingBuild(of layer: Layer, in scope: Scope) -> Effect? {
        let key = ObjectIdentifier(layer)
        if let local = entries.withLock({ observe(key, from: scope, in: &$0) }) { return local }
        guard !fresh.contains(key) else { return nil }
        return parent?.existingBuild(of: layer, in: scope)
    }

    /// An effect that shares the one build of `layer` in this memo map, running `recipe` for it
    /// when no build exists yet.
    func build(
        _ layer: Layer,
        in scope: Scope,
        _ recipe: @escaping Layer.Recipe
    ) -> Effect {
        .suspend {
            // The exit handler is in place before the candidate is published, so the build's
            // outcome reaches every waiter even when its first requester is interrupted.
            let candidate = SharedBuild(layer)
            return Effect.suspend {
                switch self.lookup(layer, from: scope, publishing: candidate) {
                case .shared(let effect): return effect
                case .owner(let build): return try recipe(self, build.scope)
                case .unshared: return try recipe(self, scope)
                }
            }
            .onExit { exit in .sync { _ = candidate.result.completeSync(with: exit) } }
        }
    }

    private func lookup(_ layer: Layer, from scope: Scope, publishing candidate: SharedBuild)
        -> Lookup
    {
        let key = ObjectIdentifier(layer)
        return entries.withLock { entries in
            if let local = observe(key, from: scope, in: &entries) { return .shared(local) }
            if !fresh.contains(key), let inherited = parent?.existingBuild(of: layer, in: scope) {
                return .shared(inherited)
            }
            guard scope.addFinalizerSync(owner: nil, release(candidate)) != nil else {
                return .unshared
            }
            entries[key] = Entry(build: candidate, users: 1)
            return .owner(candidate)
        }
    }

    /// Counts `scope` as a user of the entry for `key`, unless it is closed, and returns the
    /// effect that waits for the entry's build.
    private func observe(
        _ key: ObjectIdentifier,
        from scope: Scope,
        in entries: inout [ObjectIdentifier: Entry]
    ) -> Effect? {
        guard let entry = entries[key] else { return nil }
        if scope.addFinalizerSync(owner: nil, release(entry.build)) != nil {
            entries[key]?.users += 1
        }
        return entry.build.result.awaitValue
    }

    /// The finalizer that ends one use of `build`, closing its scope after the last.
    private func release(_ build: SharedBuild) -> @Sendable (Exit) -> Effect {
        { exit in
            .suspend {
                guard self.removeUser(of: build) else { return .void }
                return build.scope.close(exit)
            }
        }
    }

    /// Ends one use of `build`; returns whether it was the last, which removes the entry.
    private func removeUser(of build: SharedBuild) -> Bool {
        let key = ObjectIdentifier(build.layer)
        return entries.withLock { entries in
            guard let entry = entries[key], entry.build === build else { return false }
            guard entry.users == 1 else {
                entries[key]?.users -= 1
                return false
            }
            entries[key] = nil
            return true
        }
    }

    /// The memo map a build that names none uses in `context`: a fork of the context's current
    /// memo map, or a new one.
    static func forkingCurrent(in context: Context) -> MemoMap {
        guard let current = context[References.currentMemoMap] as? MemoMap else {
            return MemoMap()
        }
        return current.forkSync()
    }
}

/// One shared build of a layer: its outcome and the scope that owns its resources.
private final class SharedBuild: Sendable {
    // Holding the layer keeps its identity, the entry's key, from being reused while it lives.
    let layer: Layer
    let result = Deferred()
    let scope = Scope()

    init(_ layer: Layer) {
        self.layer = layer
    }
}

extension References {
    /// The memo map a layer build in progress uses, which nested builds fork; a ``MemoMap``, or
    /// `nil` by default.
    public static let currentMemoMap = Reference("effect/Layer/CurrentMemoMap") {
        MemoMap?.none as Any
    }
}
