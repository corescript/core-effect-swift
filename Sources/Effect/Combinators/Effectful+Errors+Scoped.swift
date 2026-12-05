import CoreEffect

extension Effectful where ScopeKind == Scoped {
    /// Transforms the typed failures of the effect, keeping defects and interruptions.
    public func mapError<NewFailure: Error>(
        _ transform: @escaping @Sendable (Failure) -> NewFailure
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: rawMapError(transform))
    }

    /// Transforms the typed failures and the value of the effect.
    public func mapBoth<NewSuccess, NewFailure: Error>(
        onFailure: @escaping @Sendable (Failure) -> NewFailure,
        onSuccess: @escaping @Sendable (Success) -> NewSuccess
    ) -> ScopedEffect<NewSuccess, NewFailure, Requirements> {
        ScopedEffect(raw: rawMapBoth(onFailure, onSuccess))
    }

    /// Recovers from a typed failure with the scoped effect `handler` builds from it.
    public func `catch`<NewFailure: Error>(
        _ handler: @escaping @Sendable (Failure) -> ScopedEffect<Success, NewFailure, Requirements>
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: rawCatch(handler))
    }

    /// Recovers from a typed failure with the effect `handler` builds from it.
    @_disfavoredOverload
    public func `catch`<NewFailure: Error>(
        _ handler: @escaping @Sendable (Failure) -> Effect<Success, NewFailure, Requirements>
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: rawCatch(handler))
    }

    /// Recovers from a typed failure that `predicate` accepts; other failures pass through.
    public func catchIf(
        _ predicate: @escaping @Sendable (Failure) -> Bool,
        handler: @escaping @Sendable (Failure) -> ScopedEffect<Success, Failure, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawCatchIf(predicate, handler))
    }

    /// Recovers from any failure, defects and interruptions included, with the scoped effect
    /// `handler` builds from the cause.
    public func catchCause<NewFailure: Error>(
        _ handler:
            @escaping @Sendable (Cause<Failure>) -> ScopedEffect<Success, NewFailure, Requirements>
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: rawCatchCause(handler))
    }

    /// Recovers from a defect with the scoped effect `handler` builds from it.
    public func catchDefect(
        _ handler: @escaping @Sendable (Defect) -> ScopedEffect<Success, Failure, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawCatchDefect(handler))
    }

    /// Recovers from a typed failure by running `fallback`.
    public func orElse<NewFailure: Error>(
        _ fallback: @escaping @Sendable () -> ScopedEffect<Success, NewFailure, Requirements>
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: rawOrElse(fallback))
    }

    /// Recovers from a typed failure by succeeding with `value`.
    public func orElseSucceed(
        _ value: @escaping @autoclosure @Sendable () -> Success
    ) -> ScopedEffect<Success, Never, Requirements> {
        ScopedEffect(raw: rawOrElse { Effect<Success, Never, Requirements>.sync(value) })
    }

    /// Runs the effect, turning a typed failure into a defect.
    public var orDie: ScopedEffect<Success, Never, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().orDie)
    }

    /// Runs the effect and succeeds with `()`, whether it succeeds or fails with a typed
    /// failure.
    public var ignore: ScopedEffect<Void, Never, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().asVoid.catch { _ in .void })
    }

    /// Runs the effect and succeeds with its value or typed failure as a `Result`.
    public var asResult: ScopedEffect<Result<Success, Failure>, Never, Requirements> {
        ScopedEffect(raw: rawAsResult)
    }

    /// Runs the effect and succeeds with its value, or `nil` when it fails with a typed failure.
    public var asOptional: ScopedEffect<Success?, Never, Requirements> {
        ScopedEffect(raw: rawAsOptional)
    }

    /// Runs the effect and succeeds with how it ended, as an ``Exit``; never fails.
    public var exit: ScopedEffect<Exit<Success, Failure>, Never, Requirements> {
        ScopedEffect(raw: rawExit)
    }

    /// Runs the effect, exposing its whole ``Cause`` as the typed failure.
    public var sandbox: ScopedEffect<Success, Cause<Failure>, Requirements> {
        ScopedEffect(raw: rawSandbox)
    }

    /// Runs an effect that fails with a ``Cause``, failing for that cause instead.
    public func unsandbox<Inner: Error>() -> ScopedEffect<Success, Inner, Requirements>
    where Failure == Cause<Inner> {
        ScopedEffect(raw: rawUnsandbox(Inner.self))
    }

    /// Runs the effect `body` builds from the cause of any failure, then fails as before.
    public func tapCause<Ignored>(
        _ body: @escaping @Sendable (Cause<Failure>) -> Effect<Ignored, Failure, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTapCause(body))
    }

    /// Runs the effect `body` builds from a typed failure, then fails as before.
    public func tapError<Ignored>(
        _ body: @escaping @Sendable (Failure) -> Effect<Ignored, Failure, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTapCause { cause in cause.firstError.map(body) })
    }

    /// Runs the effect `body` builds from a defect, then fails as before.
    public func tapDefect<Ignored>(
        _ body: @escaping @Sendable (Defect) -> Effect<Ignored, Failure, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTapCause { cause in cause.firstDefect.map(body) })
    }
}
