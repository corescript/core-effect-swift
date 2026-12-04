import CoreEffect

extension Effectful {
    func rawZipWith<Other: Effectful, Combined>(
        _ other: Other,
        concurrent: Bool,
        _ combine: @escaping @Sendable (Success, Other.Success) -> Combined
    ) -> RawEffect {
        let (first, second) = (eraseToCoreEffect(), other.eraseToCoreEffect())
        guard concurrent else {
            return first.flatMap { left in
                let left = Box(left)
                return second.map { right in
                    combine(
                        try left.unbox(as: Success.self),
                        try unbox(right, as: Other.Success.self)
                    )
                }
            }
        }
        return RawEffect.all([first, second], concurrency: .bounded(2)).map { values in
            let values = try unbox(values, as: [Any].self)
            return combine(
                try unbox(values[0], as: Success.self),
                try unbox(values[1], as: Other.Success.self)
            )
        }
    }

    func rawWhen(_ condition: RawEffect, runsWhen expected: Bool) -> RawEffect {
        let effect = eraseToCoreEffect()
        return condition.flatMap { passed in
            guard try unbox(passed, as: Bool.self) == expected else {
                return .succeed(Success?.none as Any)
            }
            return effect.map { value in Success?.some(try unbox(value, as: Success.self)) as Any }
        }
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Runs the effect and `other`, one after the other or, when `concurrent`, at once, and
    /// succeeds with both values.
    public func zip<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> Effect<(Success, Other.Success), Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == Requirements, Other.ScopeKind == Unscoped
    {
        Effect(raw: rawZipWith(other, concurrent: concurrent) { ($0, $1) })
    }

    /// Runs the effect and `other` as ``zip(_:concurrent:)`` does, keeping the effect's value.
    public func zipLeft<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> Effect<Success, Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == Requirements, Other.ScopeKind == Unscoped
    {
        Effect(raw: rawZipWith(other, concurrent: concurrent) { left, _ in left })
    }

    /// Runs the effect and `other` as ``zip(_:concurrent:)`` does, keeping the value of `other`.
    public func zipRight<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> Effect<Other.Success, Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == Requirements, Other.ScopeKind == Unscoped
    {
        Effect(raw: rawZipWith(other, concurrent: concurrent) { _, right in right })
    }

    /// Runs the effect and `other` as ``zip(_:concurrent:)`` does and combines their values.
    public func zipWith<Other: Effectful, Combined>(
        _ other: Other,
        concurrent: Bool = false,
        _ combine: @escaping @Sendable (Success, Other.Success) -> Combined
    ) -> Effect<Combined, Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == Requirements, Other.ScopeKind == Unscoped
    {
        Effect(raw: rawZipWith(other, concurrent: concurrent, combine))
    }

    /// Runs `condition`, then the effect if it succeeded with `true`; succeeds with the effect's
    /// value, or `nil` when it did not run.
    public func when(
        _ condition: Effect<Bool, Failure, Requirements>
    ) -> Effect<Success?, Failure, Requirements> {
        Effect(raw: rawWhen(condition.raw, runsWhen: true))
    }

    /// Runs `condition`, then the effect if it succeeded with `false`; succeeds with the
    /// effect's value, or `nil` when it did not run.
    public func unless(
        _ condition: Effect<Bool, Failure, Requirements>
    ) -> Effect<Success?, Failure, Requirements> {
        Effect(raw: rawWhen(condition.raw, runsWhen: false))
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Runs the effect and `other`, one after the other or, when `concurrent`, at once, and
    /// succeeds with both values.
    public func zip<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> ScopedEffect<(Success, Other.Success), Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == Requirements {
        ScopedEffect(raw: rawZipWith(other, concurrent: concurrent) { ($0, $1) })
    }

    /// Runs the effect and `other` as ``zip(_:concurrent:)`` does, keeping the effect's value.
    public func zipLeft<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> ScopedEffect<Success, Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == Requirements {
        ScopedEffect(raw: rawZipWith(other, concurrent: concurrent) { left, _ in left })
    }

    /// Runs the effect and `other` as ``zip(_:concurrent:)`` does, keeping the value of `other`.
    public func zipRight<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> ScopedEffect<Other.Success, Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == Requirements {
        ScopedEffect(raw: rawZipWith(other, concurrent: concurrent) { _, right in right })
    }

    /// Runs the effect and `other` as ``zip(_:concurrent:)`` does and combines their values.
    public func zipWith<Other: Effectful, Combined>(
        _ other: Other,
        concurrent: Bool = false,
        _ combine: @escaping @Sendable (Success, Other.Success) -> Combined
    ) -> ScopedEffect<Combined, Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == Requirements {
        ScopedEffect(raw: rawZipWith(other, concurrent: concurrent, combine))
    }

    /// Runs `condition`, then the effect if it succeeded with `true`; succeeds with the effect's
    /// value, or `nil` when it did not run.
    public func when(
        _ condition: Effect<Bool, Failure, Requirements>
    ) -> ScopedEffect<Success?, Failure, Requirements> {
        ScopedEffect(raw: rawWhen(condition.raw, runsWhen: true))
    }

    /// Runs `condition`, then the effect if it succeeded with `false`; succeeds with the
    /// effect's value, or `nil` when it did not run.
    public func unless(
        _ condition: Effect<Bool, Failure, Requirements>
    ) -> ScopedEffect<Success?, Failure, Requirements> {
        ScopedEffect(raw: rawWhen(condition.raw, runsWhen: false))
    }
}
