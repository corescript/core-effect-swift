import CoreEffect

/// A mutable cell whose updates run one at a time, so an update may itself be an effect.
///
/// Every update holds the cell's single update permit while it computes the new value, so
/// updates queue fairly behind each other and an effectful update sees no concurrent change.
/// Reads do not wait. An update that fails or is interrupted leaves the value unchanged.
public final class SynchronizedRef<Value: Sendable>: Sendable {
    let raw: CoreEffect.SynchronizedRef

    /// Creates a cell holding `initialValue`.
    public init(_ initialValue: Value) {
        raw = CoreEffect.SynchronizedRef(initialValue)
    }

    /// An effect that creates a cell holding `initialValue`.
    public static func make(_ initialValue: Value) -> Effect<SynchronizedRef, Never, NoRequirements>
    {
        .sync { SynchronizedRef(initialValue) }
    }

    /// The current value, read at once without waiting for updates in progress.
    public func getSync() -> Value {
        storedElement(raw.getSync(), as: Value.self)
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

    /// An effect that replaces the value and succeeds with the new one.
    public func setAndGet(_ value: Value) -> Effect<Value, Never, NoRequirements> {
        typed(raw.setAndGet(value), as: Value.self)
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

    /// An effect that replaces the value with `transform` of it unless that is `nil`.
    public func updateSome(
        _ transform: @escaping @Sendable (Value) -> Value?
    ) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.updateSome(Self.erased(transform)))
    }

    /// An effect that replaces the value with `transform` of it unless that is `nil`, and
    /// succeeds with the previous value.
    public func getAndUpdateSome(
        _ transform: @escaping @Sendable (Value) -> Value?
    ) -> Effect<Value, Never, NoRequirements> {
        typed(raw.getAndUpdateSome(Self.erased(transform)), as: Value.self)
    }

    /// An effect that replaces the value with `transform` of it unless that is `nil`, and
    /// succeeds with the value it holds afterwards.
    public func updateSomeAndGet(
        _ transform: @escaping @Sendable (Value) -> Value?
    ) -> Effect<Value, Never, NoRequirements> {
        typed(raw.updateSomeAndGet(Self.erased(transform)), as: Value.self)
    }

    /// An effect that applies `transform` to the value, stores the second element of the pair it
    /// returns and succeeds with the first.
    public func modify<Result>(
        _ transform: @escaping @Sendable (Value) -> (Result, Value)
    ) -> Effect<Result, Never, NoRequirements> {
        typed(
            raw.modify { value in
                let (result, next) = transform(try unbox(value, as: Value.self))
                return (result, next)
            },
            as: Result.self
        )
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

    /// `transform` as an erased transform whose `nil` keeps the value.
    private static func erased(
        _ transform: @escaping @Sendable (Value) -> Value?
    ) -> @Sendable (Any) throws -> Any? {
        { value in transform(try unbox(value, as: Value.self)).map { $0 as Any } }
    }
}
