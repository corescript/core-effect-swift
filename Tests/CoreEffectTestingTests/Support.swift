import CoreEffect
import CoreEffectTesting
import Synchronization

/// Runs `effect` on a fresh test runtime and returns its value as `Value`.
func testValue<Value>(_ effect: Effect, as type: Value.Type = Value.self) async throws -> Value {
    try Box(try await runTest(effect)).unbox(as: Value.self)
}

/// An event log that effects append to, for asserting the order things happened in.
final class Events: Sendable {
    private let storage = Mutex<[String]>([])

    /// An effect that appends `entry` when it runs.
    func record(_ entry: String) -> Effect {
        .sync { self.storage.withLock { $0.append(entry) } }
    }

    /// An effect that appends `label@<virtual milliseconds>` when it runs.
    func recordTime(_ label: String) -> Effect {
        Effect.currentTimeMilliseconds.flatMap { now in self.record("\(label)@\(now)") }
    }

    var entries: [String] {
        storage.withLock { $0 }
    }
}

extension Effect {
    /// Runs the effect `next` builds from the value cast to `Value`.
    func flatMap<Value>(
        as type: Value.Type,
        _ next: @escaping @Sendable (Value) throws -> Effect
    ) -> Effect {
        flatMap { value in try next(try Box(value).unbox(as: Value.self)) }
    }

    /// Runs `next` after this effect, ignoring its value.
    func then(_ next: @escaping @Sendable () throws -> Effect) -> Effect {
        flatMap { _ in try next() }
    }
}

extension Exit {
    /// Whether the exit is a success holding `()`.
    var isVoidSuccess: Bool {
        if case .success(let value) = self { return value.value is Void }
        return false
    }
}
