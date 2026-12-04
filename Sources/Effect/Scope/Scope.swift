import CoreEffect

/// How a scope runs its finalizers when it closes.
public enum ExecutionStrategy: Sendable, Equatable {
    /// One after another, the most recently added first.
    case sequential
    /// All at once.
    case parallel
    /// At most this many at once.
    case parallelN(Int)

    var raw: CoreEffect.ExecutionStrategy {
        switch self {
        case .sequential: .sequential
        case .parallel: .parallel
        case .parallelN(let limit): .parallelN(limit)
        }
    }

    init(raw: CoreEffect.ExecutionStrategy) {
        switch raw {
        case .sequential: self = .sequential
        case .parallel: self = .parallel
        case .parallelN(let limit): self = .parallelN(limit)
        }
    }
}

/// A registry of finalizers that run when the scope closes.
///
/// Finalizers run in reverse order of addition under ``ExecutionStrategy/sequential``, or
/// concurrently under the parallel strategies; all of them run, uninterruptibly, and their
/// failures combine into one flat cause. A finalizer added to a closed scope runs at once.
public protocol Scope: Sendable {
    /// How the scope runs its finalizers.
    var strategy: ExecutionStrategy { get }

    /// An effect that adds `finalizer` to run when the scope closes.
    func addFinalizer(
        _ finalizer: Effect<Void, Never, NoRequirements>
    ) -> Effect<Void, Never, NoRequirements>

    /// An effect that adds the finalizer `finalizer` builds from the exit the scope closes with.
    func addFinalizerExit(
        _ finalizer:
            @escaping @Sendable (Exit<Any, any Error>) -> Effect<Void, Never, NoRequirements>
    ) -> Effect<Void, Never, NoRequirements>

    /// An effect that creates a scope that closes with this one, running its finalizers with
    /// `strategy`, or this scope's strategy when `nil`.
    func fork(strategy: ExecutionStrategy?) -> Effect<CloseableScope, Never, NoRequirements>
}

/// A scope that its owner closes.
public final class CloseableScope: Scope {
    let raw: RawScope

    init(raw: RawScope) {
        self.raw = raw
    }

    /// Creates an open scope with no finalizers.
    public init(strategy: ExecutionStrategy = .sequential) {
        raw = RawScope(strategy: strategy.raw)
    }

    /// An effect that creates an open scope.
    public static func make(
        strategy: ExecutionStrategy = .sequential
    ) -> Effect<CloseableScope, Never, NoRequirements> {
        .sync { CloseableScope(strategy: strategy) }
    }

    /// How the scope runs its finalizers.
    public var strategy: ExecutionStrategy { ExecutionStrategy(raw: raw.strategy) }

    /// Whether the scope has closed.
    public var isClosed: Bool { raw.isClosed }

    /// An effect that adds `finalizer` to run when the scope closes, or runs it at once if the
    /// scope is closed.
    public func addFinalizer(
        _ finalizer: Effect<Void, Never, NoRequirements>
    ) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.addFinalizer(finalizer.raw))
    }

    /// An effect that adds the finalizer `finalizer` builds from the exit the scope closes with,
    /// or runs it at once with that exit if the scope is closed.
    public func addFinalizerExit(
        _ finalizer:
            @escaping @Sendable (Exit<Any, any Error>) -> Effect<Void, Never, NoRequirements>
    ) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.addFinalizerExit { exit in finalizer(Exit(raw: exit)).raw })
    }

    /// An effect that creates a scope closed with this one: closing this scope closes it with the
    /// same exit, and closing it first removes it from this scope.
    public func fork(
        strategy: ExecutionStrategy? = nil
    ) -> Effect<CloseableScope, Never, NoRequirements> {
        Effect(
            raw: raw.fork(strategy: strategy?.raw).map { child in
                CloseableScope(raw: try unbox(child, as: RawScope.self))
            }
        )
    }

    /// An effect that closes the scope with `exit`, running every finalizer uninterruptibly;
    /// it fails with the combined defects of the finalizers that died.
    public func close(_ exit: Exit<Any, any Error>) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.close(exit.raw))
    }
}

/// The key of the current scope in the context.
public enum ScopeService: ServiceKey {
    /// The current scope.
    public typealias Service = CloseableScope
    /// The requirement of an effect that needs the current scope.
    public typealias Requirement = any ProvidesScope
    /// The stable ID the current scope is stored under.
    public static var id: String { RawScope.id }
}

/// The requirement of an effect that needs the current scope as a service, for interop with
/// effects written as `Effect<A, E, any ProvidesScope>`; prefer ``ScopedEffect``.
public protocol ProvidesScope: Sendable {
    // swift-format-ignore: AlwaysUseLowerCamelCase
    /// Proof that a scope is in the context.
    var _witness_Scope: ServiceWitness<ScopeService> { get }
}

extension ScopeService: ErasedValueBridging {
    static func erase(_ value: Any) -> Any {
        (value as? CloseableScope)?.raw ?? value
    }

    static func project(_ value: Any) -> Any? {
        (try? unbox(value, as: RawScope.self)).map(CloseableScope.init(raw:))
    }
}

extension Scope {
    /// An effect that succeeds with the erased scope this scope closes: its own for a
    /// ``CloseableScope``, or a new one added to this scope as a finalizer.
    var rawScope: RawEffect {
        if let closeable = self as? CloseableScope { return .succeed(closeable.raw) }
        let scope = self
        return .suspend {
            let child = RawScope(strategy: scope.strategy.raw)
            return scope.addFinalizerExit { exit in Effect(raw: child.close(exit.raw)) }.raw
                .as(child)
        }
    }
}
