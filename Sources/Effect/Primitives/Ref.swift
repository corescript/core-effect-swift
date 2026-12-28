import CoreEffect

/// A mutable cell that fibers read and update atomically.
///
/// Each update runs its transform while holding the cell's lock, so concurrent updates never
/// interleave; a transform must therefore not touch the same cell.
public final class Ref<Value: Sendable>: Sendable {
    let raw: CoreEffect.Ref

    /// Creates a cell holding `initialValue`.
    public init(_ initialValue: Value) {
        raw = CoreEffect.Ref(initialValue)
    }

    /// An effect that creates a cell holding `initialValue`.
    public static func make(_ initialValue: Value) -> Effect<Ref, Never, NoRequirements> {
        .sync { Ref(initialValue) }
    }

    /// The current value, read at once.
    public func getSync() -> Value {
        // The cell only ever holds values this typed wrapper stored.
        guard let value = try? unbox(raw.getSync(), as: Value.self) else {
            preconditionFailure("A Ref<\(Value.self)> holds a value of another type.")
        }
        return value
    }

    /// Replaces the value at once.
    public func setSync(_ value: Value) {
        raw.setSync(value)
    }

    /// An effect that succeeds with the current value.
    public var get: Effect<Value, Never, NoRequirements> {
        typed(raw.get, as: Value.self)
    }

    /// An effect that replaces the value.
    public func set(_ value: Value) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.set(value))
    }

    /// An effect that replaces the value and succeeds with the previous one.
    public func getAndSet(_ value: Value) -> Effect<Value, Never, NoRequirements> {
        typed(raw.getAndSet(value), as: Value.self)
    }

    /// An effect that replaces the value with `transform` of it.
    public func update(
        _ transform: @escaping @Sendable (Value) -> Value
    ) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.update { transform(try unbox($0, as: Value.self)) })
    }

    /// An effect that replaces the value with `transform` of it and succeeds with the new value.
    public func updateAndGet(
        _ transform: @escaping @Sendable (Value) -> Value
    ) -> Effect<Value, Never, NoRequirements> {
        typed(raw.updateAndGet { transform(try unbox($0, as: Value.self)) }, as: Value.self)
    }

    /// An effect that replaces the value with `transform` of it and succeeds with the previous
    /// value.
    public func getAndUpdate(
        _ transform: @escaping @Sendable (Value) -> Value
    ) -> Effect<Value, Never, NoRequirements> {
        typed(raw.getAndUpdate { transform(try unbox($0, as: Value.self)) }, as: Value.self)
    }

    /// An effect that applies `transform` to the value, stores the second element of the pair it
    /// returns and succeeds with the first.
    public func modify<Result>(
        _ transform: @escaping @Sendable (Value) -> (Result, Value)
    ) -> Effect<Result, Never, NoRequirements> {
        typed(raw.modify { transform(try unbox($0, as: Value.self)) }, as: Result.self)
    }

    /// An effect that replaces the value with `transform` of it when that is not `nil`.
    public func updateSome(
        _ transform: @escaping @Sendable (Value) -> Value?
    ) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.updateSome { transform(try unbox($0, as: Value.self)) })
    }

    /// An effect that applies `transform` to the value and succeeds with the first element of the
    /// pair it returns, storing the second element unless it is `nil`.
    public func modifySome<Result>(
        _ transform: @escaping @Sendable (Value) -> (Result, Value?)
    ) -> Effect<Result, Never, NoRequirements> {
        typed(
            raw.modifySome { value in
                let (result, next) = transform(try unbox(value, as: Value.self))
                return (result, next.map { $0 as Any })
            },
            as: Result.self
        )
    }
}

/// The erased effect `effect` as one that succeeds with a `Success`.
func typed<Success>(_ effect: RawEffect, as _: Success.Type)
    -> Effect<Success, Never, NoRequirements>
{
    Effect(raw: effect.map { try unbox($0, as: Success.self) })
}
