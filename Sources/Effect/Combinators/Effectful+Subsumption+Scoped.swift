import CoreEffect

// The scoped counterparts of `Effectful+Subsumption.swift`: a scoped effect that needs services
// chains into effects that need none.

extension Effectful where ScopeKind == Scoped, Requirements: Sendable {
    /// `flatMap` with a scoped continuation that needs no services.
    @_disfavoredOverload
    public func flatMap<NewSuccess>(
        _ transform:
            @escaping @Sendable (Success) -> ScopedEffect<NewSuccess, Failure, NoRequirements>
    ) -> ScopedEffect<NewSuccess, Failure, Requirements> {
        ScopedEffect(raw: rawFlatMap(transform))
    }

    /// `flatMap` with a continuation that needs no services.
    @_disfavoredOverload
    public func flatMap<NewSuccess>(
        _ transform: @escaping @Sendable (Success) -> Effect<NewSuccess, Failure, NoRequirements>
    ) -> ScopedEffect<NewSuccess, Failure, Requirements> {
        ScopedEffect(raw: rawFlatMap(transform))
    }

    /// `andThen` with an effect, scoped or not, that needs no services.
    @_disfavoredOverload
    public func andThen<Next: Effectful>(
        _ next: Next
    ) -> ScopedEffect<Next.Success, Failure, Requirements>
    where Next.Failure == Failure, Next.Requirements == NoRequirements {
        ScopedEffect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }

    /// `tap` with a scoped effect that needs no services.
    @_disfavoredOverload
    public func tap<Ignored>(
        _ body: @escaping @Sendable (Success) -> ScopedEffect<Ignored, Failure, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTap(body))
    }

    /// `tap` with an effect that needs no services.
    @_disfavoredOverload
    public func tap<Ignored>(
        _ body: @escaping @Sendable (Success) -> Effect<Ignored, Failure, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTap(body))
    }

    /// `zip` with an effect, scoped or not, that needs no services.
    @_disfavoredOverload
    public func zip<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> ScopedEffect<(Success, Other.Success), Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == NoRequirements {
        ScopedEffect(raw: rawZipWith(other, concurrent: concurrent) { ($0, $1) })
    }

    /// `zipLeft` with an effect, scoped or not, that needs no services.
    @_disfavoredOverload
    public func zipLeft<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> ScopedEffect<Success, Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == NoRequirements {
        ScopedEffect(raw: rawZipWith(other, concurrent: concurrent) { left, _ in left })
    }

    /// `zipRight` with an effect, scoped or not, that needs no services.
    @_disfavoredOverload
    public func zipRight<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> ScopedEffect<Other.Success, Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == NoRequirements {
        ScopedEffect(raw: rawZipWith(other, concurrent: concurrent) { _, right in right })
    }

    /// `zipWith` with an effect, scoped or not, that needs no services.
    @_disfavoredOverload
    public func zipWith<Other: Effectful, Combined>(
        _ other: Other,
        concurrent: Bool = false,
        _ combine: @escaping @Sendable (Success, Other.Success) -> Combined
    ) -> ScopedEffect<Combined, Failure, Requirements>
    where Other.Failure == Failure, Other.Requirements == NoRequirements {
        ScopedEffect(raw: rawZipWith(other, concurrent: concurrent, combine))
    }

    /// `when` with a condition that needs no services.
    @_disfavoredOverload
    public func when(
        _ condition: Effect<Bool, Failure, NoRequirements>
    ) -> ScopedEffect<Success?, Failure, Requirements> {
        ScopedEffect(raw: rawWhen(condition.raw, runsWhen: true))
    }

    /// `unless` with a condition that needs no services.
    @_disfavoredOverload
    public func unless(
        _ condition: Effect<Bool, Failure, NoRequirements>
    ) -> ScopedEffect<Success?, Failure, Requirements> {
        ScopedEffect(raw: rawWhen(condition.raw, runsWhen: false))
    }
}

extension Effectful where ScopeKind == Scoped, Failure == Never, Requirements: Sendable {
    /// `flatMap` from a scoped effect that cannot fail into a scoped continuation that needs no
    /// services, failing as the continuation does.
    @_disfavoredOverload
    public func flatMap<NewSuccess, NewFailure: Error>(
        _ transform:
            @escaping @Sendable (Success) -> ScopedEffect<NewSuccess, NewFailure, NoRequirements>
    ) -> ScopedEffect<NewSuccess, NewFailure, Requirements> {
        ScopedEffect(raw: rawFlatMap(transform))
    }

    /// `andThen` from a scoped effect that cannot fail into an effect, scoped or not, that needs
    /// no services, failing as that effect does.
    @_disfavoredOverload
    public func andThen<Next: Effectful>(
        _ next: Next
    ) -> ScopedEffect<Next.Success, Next.Failure, Requirements>
    where Next.Requirements == NoRequirements {
        ScopedEffect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }
}
