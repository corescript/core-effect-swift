import CoreEffect

// An effect that needs no services fits wherever services are available: `NoRequirements`
// (`Any`) is the top of the requirement lattice. Each combinator that takes an effect therefore
// also takes one that needs nothing, in a disfavored overload, so that an effect needing
// services chains into `log("done")` without `.widen { $0 }`. The favored overloads, which
// take the receiver's exact requirements, still win whenever both apply, and only types are
// added: the runtime runs the same erased effect.
//
// The overloads exist only where `Requirements: Sendable`. Every requirement is a composition
// of `Provides…` protocols, which refine `Sendable`, while `NoRequirements` is not `Sendable`.
// For an effect that needs nothing, these overloads would repeat the exact ones, and where the
// exact one is itself disfavored (a scoped continuation, a failure widened from `Never`) the
// two would be ambiguous.

extension Effectful where ScopeKind == Unscoped, Requirements: Sendable {
    /// `flatMap` with a continuation that needs no services.
    @_disfavoredOverload
    public func flatMap<NewSuccess>(
        _ transform: @escaping @Sendable (Success) -> Effect<NewSuccess, Failure, NoRequirements>
    ) -> Effect<NewSuccess, Failure, Requirements> {
        Effect(raw: rawFlatMap(transform))
    }

    /// `flatMap` with a scoped continuation that needs no services; the result is scoped.
    @_disfavoredOverload
    public func flatMap<NewSuccess>(
        _ transform:
            @escaping @Sendable (Success) -> ScopedEffect<NewSuccess, Failure, NoRequirements>
    ) -> ScopedEffect<NewSuccess, Failure, Requirements> {
        ScopedEffect(raw: rawFlatMap(transform))
    }

    /// `andThen` with an effect that needs no services.
    @_disfavoredOverload
    public func andThen<Next: Effectful>(_ next: Next) -> Effect<
        Next.Success, Failure, Requirements
    >
    where
        Next.Failure == Failure, Next.Requirements == NoRequirements, Next.ScopeKind == Unscoped
    {
        Effect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }

    /// `andThen` with a scoped effect that needs no services; the result is scoped.
    @_disfavoredOverload
    public func andThen<Next: Effectful>(
        _ next: Next
    ) -> ScopedEffect<Next.Success, Failure, Requirements>
    where Next.Failure == Failure, Next.Requirements == NoRequirements, Next.ScopeKind == Scoped {
        ScopedEffect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }

    /// `tap` with an effect that needs no services.
    @_disfavoredOverload
    public func tap<Ignored>(
        _ body: @escaping @Sendable (Success) -> Effect<Ignored, Failure, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawTap(body))
    }

    /// `zip` with an effect that needs no services.
    @_disfavoredOverload
    public func zip<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> Effect<(Success, Other.Success), Failure, Requirements>
    where
        Other.Failure == Failure, Other.Requirements == NoRequirements,
        Other.ScopeKind == Unscoped
    {
        Effect(raw: rawZipWith(other, concurrent: concurrent) { ($0, $1) })
    }

    /// `zipLeft` with an effect that needs no services.
    @_disfavoredOverload
    public func zipLeft<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> Effect<Success, Failure, Requirements>
    where
        Other.Failure == Failure, Other.Requirements == NoRequirements,
        Other.ScopeKind == Unscoped
    {
        Effect(raw: rawZipWith(other, concurrent: concurrent) { left, _ in left })
    }

    /// `zipRight` with an effect that needs no services.
    @_disfavoredOverload
    public func zipRight<Other: Effectful>(
        _ other: Other,
        concurrent: Bool = false
    ) -> Effect<Other.Success, Failure, Requirements>
    where
        Other.Failure == Failure, Other.Requirements == NoRequirements,
        Other.ScopeKind == Unscoped
    {
        Effect(raw: rawZipWith(other, concurrent: concurrent) { _, right in right })
    }

    /// `zipWith` with an effect that needs no services.
    @_disfavoredOverload
    public func zipWith<Other: Effectful, Combined>(
        _ other: Other,
        concurrent: Bool = false,
        _ combine: @escaping @Sendable (Success, Other.Success) -> Combined
    ) -> Effect<Combined, Failure, Requirements>
    where
        Other.Failure == Failure, Other.Requirements == NoRequirements,
        Other.ScopeKind == Unscoped
    {
        Effect(raw: rawZipWith(other, concurrent: concurrent, combine))
    }

    /// `when` with a condition that needs no services.
    @_disfavoredOverload
    public func when(
        _ condition: Effect<Bool, Failure, NoRequirements>
    ) -> Effect<Success?, Failure, Requirements> {
        Effect(raw: rawWhen(condition.raw, runsWhen: true))
    }

    /// `unless` with a condition that needs no services.
    @_disfavoredOverload
    public func unless(
        _ condition: Effect<Bool, Failure, NoRequirements>
    ) -> Effect<Success?, Failure, Requirements> {
        Effect(raw: rawWhen(condition.raw, runsWhen: false))
    }
}

extension Effectful where ScopeKind == Unscoped, Failure == Never, Requirements: Sendable {
    /// `flatMap` from an effect that cannot fail into a continuation that needs no services,
    /// failing as the continuation does.
    @_disfavoredOverload
    public func flatMap<NewSuccess, NewFailure: Error>(
        _ transform:
            @escaping @Sendable (Success) -> Effect<NewSuccess, NewFailure, NoRequirements>
    ) -> Effect<NewSuccess, NewFailure, Requirements> {
        Effect(raw: rawFlatMap(transform))
    }

    /// `andThen` from an effect that cannot fail into an effect that needs no services, failing
    /// as that effect does.
    @_disfavoredOverload
    public func andThen<Next: Effectful>(
        _ next: Next
    ) -> Effect<Next.Success, Next.Failure, Requirements>
    where Next.Requirements == NoRequirements, Next.ScopeKind == Unscoped {
        Effect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }
}
