// The effectful updates: each runs the effect it builds from the current value while holding the
// update permit, so no other update interleaves, and stores nothing if that effect fails.
extension SynchronizedRef {
    /// An effect that replaces the value with the value of the effect `transform` builds from it.
    public func update(effect transform: @escaping @Sendable (Any) throws -> Effect) -> Effect {
        transact { value in try transform(value).map { Transition((), $0) } }
    }

    /// An effect that replaces the value with the value of the effect `transform` builds from it
    /// and succeeds with the new value.
    public func updateAndGet(effect transform: @escaping @Sendable (Any) throws -> Effect)
        -> Effect
    {
        transact { value in try transform(value).map { Transition($0, $0) } }
    }

    /// An effect that replaces the value with the value of the effect `transform` builds from it
    /// and succeeds with the previous value.
    public func getAndUpdate(effect transform: @escaping @Sendable (Any) throws -> Effect)
        -> Effect
    {
        transact { value in
            let previous = Box(value)
            return try transform(value).map { Transition(previous.value, $0) }
        }
    }

    /// An effect that replaces the value with the value of the effect `transform` builds from it,
    /// an `Optional`, unless that is `nil`.
    public func updateSome(effect transform: @escaping @Sendable (Any) throws -> Effect)
        -> Effect
    {
        transact { value in try transform(value).map { Transition((), Box.unwrapping($0)) } }
    }

    /// An effect that replaces the value as ``updateSome(effect:)`` does and succeeds with the
    /// previous value.
    public func getAndUpdateSome(effect transform: @escaping @Sendable (Any) throws -> Effect)
        -> Effect
    {
        transact { value in
            let previous = Box(value)
            return try transform(value).map { Transition(previous.value, Box.unwrapping($0)) }
        }
    }

    /// An effect that replaces the value as ``updateSome(effect:)`` does and succeeds with the
    /// value it holds afterwards.
    public func updateSomeAndGet(effect transform: @escaping @Sendable (Any) throws -> Effect)
        -> Effect
    {
        transact { value in
            let previous = Box(value)
            return try transform(value).map { optional in
                let next = Box.unwrapping(optional)
                return Transition(next ?? previous.value, next)
            }
        }
    }

    /// An effect that runs the effect `transform` builds from the value, which succeeds with a
    /// pair `(result, newValue)`, stores the new value and succeeds with the result.
    ///
    /// A value that is not a pair is a ``TypeMismatchDefect``.
    public func modify(effect transform: @escaping @Sendable (Any) throws -> Effect) -> Effect {
        transact { value in
            try transform(value).map { pair in
                let (result, next) = try Box(pair).unbox(as: (Any, Any).self)
                return Transition(result, next)
            }
        }
    }

    /// An effect that runs the effect `transform` builds from the value, which succeeds with a
    /// pair `(result, newValue?)`, stores the new value unless it is `nil` and succeeds with the
    /// result, as Effect 4's `modifySomeEffect` does.
    ///
    /// A value that is not such a pair is a ``TypeMismatchDefect``.
    public func modifySome(effect transform: @escaping @Sendable (Any) throws -> Effect) -> Effect {
        transact { value in
            try transform(value).map { pair in
                let (result, next) = try Box(pair).unbox(as: (Any, Any?).self)
                return Transition(result, next)
            }
        }
    }
}

extension Box {
    /// The value wrapped in `value` when it is an `Optional` of any type, carried as `Any`;
    /// `value` itself otherwise.
    static func unwrapping(_ value: Any) -> Any? {
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle == .optional else { return value }
        return mirror.children.first?.value
    }
}
