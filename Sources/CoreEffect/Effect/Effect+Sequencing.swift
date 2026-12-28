extension Effect {
    /// Runs this effect, then the effect `transform` builds from its value.
    public func flatMap(_ transform: @escaping @Sendable (Any) throws -> Effect) -> Effect {
        Effect(.flatMap(transform), child: self)
    }

    /// Runs this effect and transforms its value.
    public func map(_ transform: @escaping @Sendable (Any) throws -> Any) -> Effect {
        Effect(.map(transform), child: self)
    }

    /// Runs this effect, then `next`, succeeding with the value of `next`.
    public func andThen(_ next: Effect) -> Effect {
        flatMap { _ in next }
    }

    /// Runs this effect and succeeds with `value` instead of its value.
    public func `as`(_ value: Any) -> Effect {
        let value = Box(value)
        return map { _ in value.value }
    }

    /// Runs this effect and succeeds with `()` instead of its value.
    public var asVoid: Effect {
        map { _ in () }
    }

    /// Runs this effect, then the effect `body` builds from its value, keeping this effect's
    /// value.
    public func tap(_ body: @escaping @Sendable (Any) throws -> Effect) -> Effect {
        flatMap { value in
            let kept = Box(value)
            return try body(value).map { _ in kept.value }
        }
    }
}
