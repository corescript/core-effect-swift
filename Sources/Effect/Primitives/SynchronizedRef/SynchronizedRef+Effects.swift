import CoreEffect

// The effectful updates: each runs the effect its closure builds from the current value while
// holding the update permit, fails as that effect does without storing anything, and needs the
// services that effect needs.

extension SynchronizedRef {
    /// An effect that replaces the value with the value of the effect `transform` builds from it.
    public func update<Failure: Error, Requirements>(
        effect transform: @escaping @Sendable (Value) -> Effect<Value, Failure, Requirements>
    ) -> Effect<Void, Failure, Requirements> {
        Effect(raw: raw.update(effect: { transform(try unbox($0, as: Value.self)).raw }))
    }

    /// An effect that replaces the value with the value of the effect `transform` builds from it
    /// and succeeds with the new value.
    public func updateAndGet<Failure: Error, Requirements>(
        effect transform: @escaping @Sendable (Value) -> Effect<Value, Failure, Requirements>
    ) -> Effect<Value, Failure, Requirements> {
        Effect(
            raw: raw.updateAndGet(effect: { transform(try unbox($0, as: Value.self)).raw })
                .map { try unbox($0, as: Value.self) }
        )
    }

    /// An effect that replaces the value with the value of the effect `transform` builds from it
    /// and succeeds with the previous value.
    public func getAndUpdate<Failure: Error, Requirements>(
        effect transform: @escaping @Sendable (Value) -> Effect<Value, Failure, Requirements>
    ) -> Effect<Value, Failure, Requirements> {
        Effect(
            raw: raw.getAndUpdate(effect: { transform(try unbox($0, as: Value.self)).raw })
                .map { try unbox($0, as: Value.self) }
        )
    }

    /// An effect that replaces the value with the value of the effect `transform` builds from it
    /// unless that is `nil`.
    public func updateSome<Failure: Error, Requirements>(
        effect transform: @escaping @Sendable (Value) -> Effect<Value?, Failure, Requirements>
    ) -> Effect<Void, Failure, Requirements> {
        Effect(raw: raw.updateSome(effect: Self.erased(transform)))
    }

    /// An effect that replaces the value as ``updateSome(effect:)`` does and succeeds with the
    /// previous value.
    public func getAndUpdateSome<Failure: Error, Requirements>(
        effect transform: @escaping @Sendable (Value) -> Effect<Value?, Failure, Requirements>
    ) -> Effect<Value, Failure, Requirements> {
        Effect(
            raw: raw.getAndUpdateSome(effect: Self.erased(transform))
                .map { try unbox($0, as: Value.self) }
        )
    }

    /// An effect that replaces the value as ``updateSome(effect:)`` does and succeeds with the
    /// value it holds afterwards.
    public func updateSomeAndGet<Failure: Error, Requirements>(
        effect transform: @escaping @Sendable (Value) -> Effect<Value?, Failure, Requirements>
    ) -> Effect<Value, Failure, Requirements> {
        Effect(
            raw: raw.updateSomeAndGet(effect: Self.erased(transform))
                .map { try unbox($0, as: Value.self) }
        )
    }

    /// An effect that runs the effect `transform` builds from the value, stores the second
    /// element of the pair it succeeds with and succeeds with the first.
    public func modify<Result, Failure: Error, Requirements>(
        effect transform:
            @escaping @Sendable (Value) -> Effect<(Result, Value), Failure, Requirements>
    ) -> Effect<Result, Failure, Requirements> {
        let erased: @Sendable (Any) throws -> RawEffect = { value in
            transform(try unbox(value, as: Value.self)).raw.map { pair in
                let (result, next) = try unbox(pair, as: (Result, Value).self)
                return (result as Any, next as Any)
            }
        }
        return Effect(raw: raw.modify(effect: erased).map { try unbox($0, as: Result.self) })
    }

    /// An effect that runs the effect `transform` builds from the value and succeeds with the
    /// first element of the pair it succeeds with, storing the second unless it is `nil`.
    public func modifySome<Result, Failure: Error, Requirements>(
        effect transform:
            @escaping @Sendable (Value) -> Effect<(Result, Value?), Failure, Requirements>
    ) -> Effect<Result, Failure, Requirements> {
        let erased: @Sendable (Any) throws -> RawEffect = { value in
            transform(try unbox(value, as: Value.self)).raw.map { pair in
                let (result, next) = try unbox(pair, as: (Result, Value?).self)
                return (result as Any, next.map { $0 as Any })
            }
        }
        return Effect(raw: raw.modifySome(effect: erased).map { try unbox($0, as: Result.self) })
    }

    /// `transform` as an erased transform whose effect succeeds with an `Optional<Any>`, `nil`
    /// to keep the value.
    private static func erased<Failure: Error, Requirements>(
        _ transform: @escaping @Sendable (Value) -> Effect<Value?, Failure, Requirements>
    ) -> @Sendable (Any) throws -> RawEffect {
        { value in
            transform(try unbox(value, as: Value.self)).raw.map { next in
                try unbox(next, as: Value?.self).map { $0 as Any } as Any
            }
        }
    }
}
