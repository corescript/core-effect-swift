import CoreEffect

// Every combinator is implemented once, on the erased effect, by an internal `raw…` method
// shared by all `Effectful` types. The public methods come in two sets that differ only in
// their result type: an unscoped effect's combinators return `Effect`, a scoped effect's return
// `ScopedEffect`, so a chain that involves a scoped effect anywhere stays scoped.

extension Effectful {
    func rawMap<NewSuccess>(
        _ transform: @escaping @Sendable (Success) -> NewSuccess
    ) -> RawEffect {
        eraseToCoreEffect().map { value in transform(try unbox(value, as: Success.self)) }
    }

    func rawFlatMap<Next: Effectful>(_ transform: @escaping @Sendable (Success) -> Next)
        -> RawEffect
    {
        eraseToCoreEffect().flatMap { value in
            transform(try unbox(value, as: Success.self)).eraseToCoreEffect()
        }
    }

    func rawTap<Next: Effectful>(_ body: @escaping @Sendable (Success) -> Next) -> RawEffect {
        eraseToCoreEffect().tap { value in
            body(try unbox(value, as: Success.self)).eraseToCoreEffect()
        }
    }

    func rawFlatten<Inner: Effectful>(_: Inner.Type) -> RawEffect {
        eraseToCoreEffect().flatMap { value in
            try unbox(value, as: Inner.self).eraseToCoreEffect()
        }
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Returns the effect as one that needs `NewRequirements`, which must include its own.
    ///
    /// `proof` is never called: `{ $0 }` type-checks exactly when a `NewRequirements` value
    /// converts to `Requirements`, that is, when `NewRequirements` lists every protocol
    /// `Requirements` does.
    public func widen<NewRequirements>(
        _ proof: (NewRequirements) -> Requirements
    ) -> Effect<Success, Failure, NewRequirements> {
        Effect(raw: eraseToCoreEffect())
    }

    /// Returns the effect as one that fails with any error.
    public func widenFailure() -> Effect<Success, any Error, Requirements> {
        Effect(raw: eraseToCoreEffect())
    }

    /// Transforms the value the effect succeeds with.
    public func map<NewSuccess>(
        _ transform: @escaping @Sendable (Success) -> NewSuccess
    ) -> Effect<NewSuccess, Failure, Requirements> {
        Effect(raw: rawMap(transform))
    }

    /// Runs the effect, then the effect `transform` builds from its value.
    public func flatMap<NewSuccess>(
        _ transform: @escaping @Sendable (Success) -> Effect<NewSuccess, Failure, Requirements>
    ) -> Effect<NewSuccess, Failure, Requirements> {
        Effect(raw: rawFlatMap(transform))
    }

    /// Runs the effect, then the scoped effect `transform` builds from its value; the result is
    /// scoped.
    @_disfavoredOverload
    public func flatMap<NewSuccess>(
        _ transform:
            @escaping @Sendable (Success) -> ScopedEffect<NewSuccess, Failure, Requirements>
    ) -> ScopedEffect<NewSuccess, Failure, Requirements> {
        ScopedEffect(raw: rawFlatMap(transform))
    }

    /// Runs the effect, then `next`, succeeding with the value of `next`.
    public func andThen<Next: Effectful>(_ next: Next) -> Effect<
        Next.Success, Failure, Requirements
    >
    where Next.Failure == Failure, Next.Requirements == Requirements, Next.ScopeKind == Unscoped {
        Effect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }

    /// Runs the effect, then the scoped effect `next`; the result is scoped.
    public func andThen<Next: Effectful>(
        _ next: Next
    ) -> ScopedEffect<Next.Success, Failure, Requirements>
    where Next.Failure == Failure, Next.Requirements == Requirements, Next.ScopeKind == Scoped {
        ScopedEffect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }

    /// Runs the effect and succeeds with `value` instead of its value.
    public func `as`<NewSuccess>(_ value: NewSuccess) -> Effect<NewSuccess, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().as(value))
    }

    /// Runs the effect and succeeds with `()` instead of its value.
    public var asVoid: Effect<Void, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().asVoid)
    }

    /// Runs the effect, then the effect `body` builds from its value, keeping the effect's value.
    public func tap<Ignored>(
        _ body: @escaping @Sendable (Success) -> Effect<Ignored, Failure, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawTap(body))
    }

    /// Runs the effect, then the effect it succeeds with.
    public func flatten<Inner>() -> Effect<Inner, Failure, Requirements>
    where Success == Effect<Inner, Failure, Requirements> {
        Effect(raw: rawFlatten(Success.self))
    }
}

extension Effectful where ScopeKind == Unscoped, Failure == Never {
    /// Runs the effect, which cannot fail, then the effect `transform` builds from its value,
    /// failing as that effect does.
    @_disfavoredOverload
    public func flatMap<NewSuccess, NewFailure: Error>(
        _ transform: @escaping @Sendable (Success) -> Effect<NewSuccess, NewFailure, Requirements>
    ) -> Effect<NewSuccess, NewFailure, Requirements> {
        Effect(raw: rawFlatMap(transform))
    }

    /// Runs the effect, which cannot fail, then `next`, failing as `next` does.
    @_disfavoredOverload
    public func andThen<Next: Effectful>(
        _ next: Next
    ) -> Effect<Next.Success, Next.Failure, Requirements>
    where Next.Requirements == Requirements, Next.ScopeKind == Unscoped {
        Effect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }

    /// Returns the effect, which cannot fail, as one that fails with `NewFailure`.
    public func widenFailure<NewFailure: Error>(
        to type: NewFailure.Type = NewFailure.self
    ) -> Effect<Success, NewFailure, Requirements> {
        Effect(raw: eraseToCoreEffect())
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Returns the effect as one that needs `NewRequirements`, which must include its own.
    ///
    /// `proof` is never called: `{ $0 }` type-checks exactly when `NewRequirements` lists every
    /// protocol `Requirements` does.
    public func widen<NewRequirements>(
        _ proof: (NewRequirements) -> Requirements
    ) -> ScopedEffect<Success, Failure, NewRequirements> {
        ScopedEffect(raw: eraseToCoreEffect())
    }

    /// Returns the effect as one that fails with any error.
    public func widenFailure() -> ScopedEffect<Success, any Error, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect())
    }

    /// Transforms the value the effect succeeds with.
    public func map<NewSuccess>(
        _ transform: @escaping @Sendable (Success) -> NewSuccess
    ) -> ScopedEffect<NewSuccess, Failure, Requirements> {
        ScopedEffect(raw: rawMap(transform))
    }

    /// Runs the effect, then the scoped effect `transform` builds from its value.
    public func flatMap<NewSuccess>(
        _ transform:
            @escaping @Sendable (Success) -> ScopedEffect<NewSuccess, Failure, Requirements>
    ) -> ScopedEffect<NewSuccess, Failure, Requirements> {
        ScopedEffect(raw: rawFlatMap(transform))
    }

    /// Runs the effect, then the effect `transform` builds from its value.
    @_disfavoredOverload
    public func flatMap<NewSuccess>(
        _ transform: @escaping @Sendable (Success) -> Effect<NewSuccess, Failure, Requirements>
    ) -> ScopedEffect<NewSuccess, Failure, Requirements> {
        ScopedEffect(raw: rawFlatMap(transform))
    }

    /// Runs the effect, then `next`, succeeding with the value of `next`.
    public func andThen<Next: Effectful>(
        _ next: Next
    ) -> ScopedEffect<Next.Success, Failure, Requirements>
    where Next.Failure == Failure, Next.Requirements == Requirements {
        ScopedEffect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }

    /// Runs the effect and succeeds with `value` instead of its value.
    public func `as`<NewSuccess>(
        _ value: NewSuccess
    ) -> ScopedEffect<NewSuccess, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().as(value))
    }

    /// Runs the effect and succeeds with `()` instead of its value.
    public var asVoid: ScopedEffect<Void, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().asVoid)
    }

    /// Runs the effect, then the scoped effect `body` builds from its value, keeping the
    /// effect's value.
    public func tap<Ignored>(
        _ body: @escaping @Sendable (Success) -> ScopedEffect<Ignored, Failure, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTap(body))
    }

    /// Runs the effect, then the effect `body` builds from its value, keeping the effect's value.
    @_disfavoredOverload
    public func tap<Ignored>(
        _ body: @escaping @Sendable (Success) -> Effect<Ignored, Failure, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTap(body))
    }

    /// Runs the effect, then the scoped effect it succeeds with.
    public func flatten<Inner>() -> ScopedEffect<Inner, Failure, Requirements>
    where Success == ScopedEffect<Inner, Failure, Requirements> {
        ScopedEffect(raw: rawFlatten(Success.self))
    }
}

extension Effectful where ScopeKind == Scoped, Failure == Never {
    /// Runs the effect, which cannot fail, then the scoped effect `transform` builds from its
    /// value, failing as that effect does.
    @_disfavoredOverload
    public func flatMap<NewSuccess, NewFailure: Error>(
        _ transform:
            @escaping @Sendable (Success) -> ScopedEffect<NewSuccess, NewFailure, Requirements>
    ) -> ScopedEffect<NewSuccess, NewFailure, Requirements> {
        ScopedEffect(raw: rawFlatMap(transform))
    }

    /// Runs the effect, which cannot fail, then `next`, failing as `next` does.
    @_disfavoredOverload
    public func andThen<Next: Effectful>(
        _ next: Next
    ) -> ScopedEffect<Next.Success, Next.Failure, Requirements>
    where Next.Requirements == Requirements {
        ScopedEffect(raw: eraseToCoreEffect().andThen(next.eraseToCoreEffect()))
    }

    /// Returns the effect, which cannot fail, as one that fails with `NewFailure`.
    public func widenFailure<NewFailure: Error>(
        to type: NewFailure.Type = NewFailure.self
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect())
    }
}
