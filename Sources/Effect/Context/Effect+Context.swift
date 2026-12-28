import CoreEffect

// The statics use contextual `where` clauses, not generic results, so that `Effect.service(K.self)`
// infers `Effect`'s own parameters from the key.

extension Effect {
    /// An effect that succeeds with the service `key` names, and needs it.
    public static func service<Key: ServiceKey>(_ key: Key.Type) -> Effect
    where Success == Key.Service, Failure == Never, Requirements == Key.Requirement {
        Effect(
            raw: RawEffect.service(Key.id).map {
                try projectedValue($0, for: key, as: Success.self)
            }
        )
    }

    /// An effect that succeeds with the service `tag` names, and needs it.
    public static func service(_ tag: ServiceTag<Success, Requirements>) -> Effect
    where Failure == Never {
        Effect(raw: RawEffect.service(tag.id).map { try unbox($0, as: Success.self) })
    }

    /// An effect that succeeds with the service `key` names, or `nil` when the context does not
    /// hold it; it needs nothing.
    public static func optionalService<Key: ServiceKey>(_ key: Key.Type) -> Effect
    where Success == Key.Service?, Failure == Never, Requirements == NoRequirements {
        Effect(
            raw: RawEffect.optionalService(Key.id).map { value in
                try unbox(value, as: Any?.self).map { value in
                    try projectedValue(value, for: key, as: Key.Service.self)
                } as Any
            }
        )
    }

    /// An effect that succeeds with the value of the reference `key` names: the one provided, or
    /// its default.
    public static func reference<Key: ReferenceKey>(_ key: Key.Type) -> Effect
    where Success == Key.Value, Failure == Never, Requirements == NoRequirements {
        Effect(
            raw: RawEffect.reference(ReferenceRegistry.reference(for: key)).map { value in
                try projectedValue(value, for: key, as: Key.Value.self)
            }
        )
    }

    /// An effect that succeeds with the fiber's context, typed by the services it needs.
    public static func context() -> Effect
    where Success == Context<Requirements>, Failure == Never {
        Effect(
            raw: RawEffect.context.map {
                Context<Requirements>(raw: try unbox($0, as: RawContext.self))
            }
        )
    }
}

extension Effectful {
    func rawProvidingService<Key: ServiceKey>(_ key: Key.Type, _ value: Key.Service) -> RawEffect {
        eraseToCoreEffect().providingService(Key.id, erasedValue(value, for: key))
    }

    func rawLocally<Key: ReferenceKey>(_ key: Key.Type, _ value: Key.Value) -> RawEffect {
        eraseToCoreEffect().locally(
            ReferenceRegistry.reference(for: key),
            erasedValue(value, for: key)
        )
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Runs the effect with `value` as the service `key` names, which is all it needs.
    public func providingService<Key: ServiceKey>(
        _ key: Key.Type,
        _ value: Key.Service
    ) -> Effect<Success, Failure, NoRequirements> where Requirements == Key.Requirement {
        Effect(raw: rawProvidingService(key, value))
    }

    /// Runs the effect with the reference `key` names set to `value`.
    public func providingReference<Key: ReferenceKey>(
        _ key: Key.Type,
        _ value: Key.Value
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawLocally(key, value))
    }

    /// Runs the effect with the reference `key` names set to `value`, as Effect's `locally`.
    public func locally<Key: ReferenceKey>(
        _ key: Key.Type,
        _ value: Key.Value
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawLocally(key, value))
    }

    /// Runs the effect with every service and reference of `context` added to the fiber's.
    public func providingContext(
        _ context: Context<Requirements>
    ) -> Effect<Success, Failure, NoRequirements> {
        Effect(raw: eraseToCoreEffect().providingContext(context.raw))
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Runs the effect with `value` as the service `key` names, which is all it needs.
    public func providingService<Key: ServiceKey>(
        _ key: Key.Type,
        _ value: Key.Service
    ) -> ScopedEffect<Success, Failure, NoRequirements> where Requirements == Key.Requirement {
        ScopedEffect(raw: rawProvidingService(key, value))
    }

    /// Runs the effect with the reference `key` names set to `value`.
    public func providingReference<Key: ReferenceKey>(
        _ key: Key.Type,
        _ value: Key.Value
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawLocally(key, value))
    }

    /// Runs the effect with the reference `key` names set to `value`, as Effect's `locally`.
    public func locally<Key: ReferenceKey>(
        _ key: Key.Type,
        _ value: Key.Value
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawLocally(key, value))
    }

    /// Runs the effect with every service and reference of `context` added to the fiber's.
    public func providingContext(
        _ context: Context<Requirements>
    ) -> ScopedEffect<Success, Failure, NoRequirements> {
        ScopedEffect(raw: eraseToCoreEffect().providingContext(context.raw))
    }
}
