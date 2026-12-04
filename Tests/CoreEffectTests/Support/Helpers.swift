import CoreEffect
import Synchronization

/// An event log that effects append to, for asserting the order things happened in.
final class Log: Sendable {
    private let storage = Mutex<[String]>([])

    /// An effect that appends `entry` when it runs.
    func record(_ entry: String) -> Effect {
        .sync { self.append(entry) }
    }

    func append(_ entry: String) {
        storage.withLock { $0.append(entry) }
    }

    var entries: [String] {
        storage.withLock { $0 }
    }
}

/// Runs `effect` on a root fiber and returns its value, throwing its failure.
func run(_ effect: Effect) async throws -> Any {
    try await Effect.run(effect)
}

/// Runs `effect` on a root fiber and returns its exit.
func runExit(_ effect: Effect) async -> Exit {
    await Effect.runExit(effect)
}

/// Starts `effect` on a detached fiber that runs on the calling task until it first suspends, and
/// returns the fiber once it has.
func forkImmediately(_ effect: Effect) async throws -> Fiber {
    try await value(effect.forkDetached(options: ForkOptions(startsImmediately: true)))
}

/// Runs `effect` and returns its value as `Value`.
func value<Value>(_ effect: Effect, as type: Value.Type = Value.self) async throws -> Value {
    try Box(try await run(effect)).unbox(as: Value.self)
}

extension Exit {
    /// The exit in Effect's notation with fiber IDs dropped: `Success(1)` or
    /// `Failure(Fail("e"), Die(…), Interrupt)`.
    var shape: String {
        switch self {
        case .success(let value): "Success(\(String(reflecting: value.value)))"
        case .failure(let cause): "Failure(\(cause.shape))"
        }
    }
}

extension Cause {
    /// The reasons in Effect's notation with fiber IDs dropped.
    var shape: String {
        reasons.map { reason in
            switch reason {
            case .failure(let error): "Fail(\(String(reflecting: error.value)))"
            case .defect(let defect): "Die(\(String(reflecting: defect.value)))"
            case .interruption: "Interrupt"
            }
        }
        .joined(separator: ", ")
    }
}

extension Effect {
    /// Casts the value to `Value` with a defect on mismatch, for chaining typed steps in tests.
    func map<Value, Result>(
        as type: Value.Type,
        _ transform: @escaping @Sendable (Value) throws -> Result
    ) -> Effect {
        map { value in try transform(try Box(value).unbox(as: Value.self)) }
    }

    /// Runs the effect `next` builds from the value cast to `Value`.
    func flatMap<Value>(
        as type: Value.Type,
        _ next: @escaping @Sendable (Value) throws -> Effect
    ) -> Effect {
        flatMap { value in try next(try Box(value).unbox(as: Value.self)) }
    }
}

extension Deferred {
    /// Completes the deferred with `()`, at once.
    func open() {
        _ = completeSync(with: .void)
    }
}

/// Repeats `effect` forever.
func forever(_ effect: Effect) -> Effect {
    effect.flatMap { _ in forever(effect) }
}
