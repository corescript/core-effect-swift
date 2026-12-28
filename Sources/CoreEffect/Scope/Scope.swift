import Synchronization

/// How a scope runs its finalizers when it closes.
public enum ExecutionStrategy: Sendable, Equatable {
    /// One after another, the most recently added first.
    case sequential
    /// All at once.
    case parallel
    /// At most this many at once.
    case parallelN(Int)
}

/// A registry of finalizers that run when the scope closes.
///
/// Finalizers run in reverse order of addition under ``ExecutionStrategy/sequential``, and all
/// of them run, uninterruptibly, even when some fail; their failures combine into one flat cause.
/// A finalizer added to a closed scope runs at once with the exit the scope closed with.
public final class Scope: Sendable {
    /// The context ID under which effects find the current scope.
    public static let id = "effect/Scope"

    /// How the scope runs its finalizers.
    public let strategy: ExecutionStrategy

    struct Entry: Sendable {
        let key: Int
        /// The fiber a `fork(in:)` finalizer interrupts; a parallel close skips it on that fiber.
        let owner: Fiber?
        let finalizer: @Sendable (Exit) throws -> Effect
    }

    private struct State {
        var entries: [Entry] = []
        var nextKey = 0
        var exit: Exit?
        /// The finalizer that closes this scope with the scope it was forked from.
        var parent: (scope: Scope, key: Int)?
    }

    private let state = Mutex(State())

    /// Creates an open scope with no finalizers.
    public init(strategy: ExecutionStrategy = .sequential) {
        self.strategy = strategy
    }

    /// An effect that creates an open scope.
    public static func make(strategy: ExecutionStrategy = .sequential) -> Effect {
        .sync { Scope(strategy: strategy) }
    }

    /// Whether the scope has closed.
    public var isClosed: Bool {
        state.withLock { $0.exit != nil }
    }

    /// An effect that adds `finalizer` to run when the scope closes, or runs it at once if the
    /// scope is closed.
    public func addFinalizer(_ finalizer: Effect) -> Effect {
        addFinalizerExit { _ in finalizer }
    }

    /// An effect that adds the finalizer `finalizer` builds from the scope's closing exit, or
    /// runs it at once with that exit if the scope is closed.
    public func addFinalizerExit(_ finalizer: @escaping @Sendable (Exit) throws -> Effect) -> Effect
    {
        .suspend {
            if case .closed(let exit) = self.register(owner: nil, finalizer) {
                return try finalizer(exit)
            }
            return .void
        }
    }

    /// An effect that creates a scope closed with this one: closing this scope closes it with the
    /// same exit, and closing it first removes it from this scope.
    public func fork(strategy: ExecutionStrategy? = nil) -> Effect {
        .sync { self.forkSync(strategy: strategy ?? self.strategy) }
    }

    func forkSync(strategy: ExecutionStrategy) -> Scope {
        let child = Scope(strategy: strategy)
        switch register(owner: nil, { exit in child.close(exit) }) {
        case .added(let key):
            child.state.withLock { $0.parent = (self, key) }
        case .closed(let exit):
            child.state.withLock { $0.exit = exit }
        }
        return child
    }

    enum Registration {
        case added(key: Int)
        case closed(Exit)
    }

    func register(owner: Fiber?, _ finalizer: @escaping @Sendable (Exit) throws -> Effect)
        -> Registration
    {
        state.withLock { state in
            if let exit = state.exit { return .closed(exit) }
            let key = state.nextKey
            state.nextKey += 1
            state.entries.append(Entry(key: key, owner: owner, finalizer: finalizer))
            return .added(key: key)
        }
    }

    /// Adds a finalizer unless the scope is closed; returns its key, or `nil` when closed.
    func addFinalizerSync(owner: Fiber?, _ finalizer: @escaping @Sendable (Exit) throws -> Effect)
        -> Int?
    {
        guard case .added(let key) = register(owner: owner, finalizer) else { return nil }
        return key
    }

    func removeFinalizerSync(_ key: Int) {
        state.withLock { state in state.entries.removeAll { $0.key == key } }
    }

    /// Marks the scope closed with `exit` and takes its finalizers, most recent first; `nil` when
    /// it was already closed.
    func takeFinalizersForClose(_ exit: Exit) -> [Entry]? {
        let taken = state.withLock { state -> (entries: [Entry], parent: (Scope, Int)?)? in
            guard state.exit == nil else { return nil }
            state.exit = exit
            defer {
                state.entries = []
                state.parent = nil
            }
            return (state.entries.reversed(), state.parent)
        }
        guard let taken else { return nil }
        if let (parent, key) = taken.parent { parent.removeFinalizerSync(key) }
        return taken.entries
    }
}
