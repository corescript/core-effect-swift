import CoreEffect

// Typed recovery follows Effect 4: `catch`, `catchIf` and `orElse` recover from a cause of
// failures, also when it holds interruptions, through its first failure; a cause holding a
// defect bypasses them. `catchDefect` and `catchCause` see defects.

extension Effectful {
    func rawMapError<NewFailure: Error>(
        _ transform: @escaping @Sendable (Failure) -> NewFailure
    ) -> RawEffect {
        eraseToCoreEffect().mapError { error in transform(try unboxFailure(error, as: Failure.self))
        }
    }

    func rawMapBoth<NewSuccess, NewFailure: Error>(
        _ onFailure: @escaping @Sendable (Failure) -> NewFailure,
        _ onSuccess: @escaping @Sendable (Success) -> NewSuccess
    ) -> RawEffect {
        rawMapError(onFailure).map { value in onSuccess(try unbox(value, as: Success.self)) }
    }

    func rawCatch<Handler: Effectful>(_ handler: @escaping @Sendable (Failure) -> Handler)
        -> RawEffect
    {
        eraseToCoreEffect().catch { error in
            handler(try unboxFailure(error, as: Failure.self)).eraseToCoreEffect()
        }
    }

    func rawCatchIf<Handler: Effectful>(
        _ predicate: @escaping @Sendable (Failure) -> Bool,
        _ handler: @escaping @Sendable (Failure) -> Handler
    ) -> RawEffect {
        eraseToCoreEffect().catchIf(
            { error in predicate(try unboxFailure(error, as: Failure.self)) },
            { error in handler(try unboxFailure(error, as: Failure.self)).eraseToCoreEffect() }
        )
    }

    func rawCatchCause<Handler: Effectful>(
        _ handler: @escaping @Sendable (Cause<Failure>) -> Handler
    ) -> RawEffect {
        eraseToCoreEffect().catchCause { cause in handler(Cause(raw: cause)).eraseToCoreEffect() }
    }

    func rawCatchDefect<Handler: Effectful>(_ handler: @escaping @Sendable (Defect) -> Handler)
        -> RawEffect
    {
        eraseToCoreEffect().catchDefect { defect in
            handler(Defect(box: Box(defect))).eraseToCoreEffect()
        }
    }

    func rawOrElse<Fallback: Effectful>(_ fallback: @escaping @Sendable () -> Fallback)
        -> RawEffect
    {
        eraseToCoreEffect().orElse { fallback().eraseToCoreEffect() }
    }

    var rawExit: RawEffect {
        eraseToCoreEffect().exit.map { exit in
            Exit<Success, Failure>(raw: try unbox(exit, as: RawExit.self))
        }
    }

    var rawAsResult: RawEffect {
        eraseToCoreEffect()
            .map { value in Result<Success, Failure>.success(try unbox(value, as: Success.self)) }
            .catch { error in
                .succeed(
                    Result<Success, Failure>.failure(try unboxFailure(error, as: Failure.self))
                )
            }
    }

    var rawAsOptional: RawEffect {
        eraseToCoreEffect()
            .map { value in Success?.some(try unbox(value, as: Success.self)) as Any }
            .catch { _ in .succeed(Success?.none as Any) }
    }

    var rawSandbox: RawEffect {
        eraseToCoreEffect().catchCause { cause in .fail(Cause<Failure>(raw: cause)) }
    }

    func rawUnsandbox<Inner: Error>(_: Inner.Type) -> RawEffect where Failure == Cause<Inner> {
        eraseToCoreEffect().catch { cause in .failCause(try unbox(cause, as: Cause<Inner>.self).raw)
        }
    }

    func rawTapCause<Tap: Effectful>(
        _ select: @escaping @Sendable (Cause<Failure>) -> Tap?
    ) -> RawEffect {
        eraseToCoreEffect().catchCause { cause in
            guard let tap = select(Cause(raw: cause)) else { return .failCause(cause) }
            return tap.eraseToCoreEffect().andThen(.failCause(cause))
        }
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Transforms the typed failures of the effect, keeping defects and interruptions.
    public func mapError<NewFailure: Error>(
        _ transform: @escaping @Sendable (Failure) -> NewFailure
    ) -> Effect<Success, NewFailure, Requirements> {
        Effect(raw: rawMapError(transform))
    }

    /// Transforms the typed failures and the value of the effect.
    public func mapBoth<NewSuccess, NewFailure: Error>(
        onFailure: @escaping @Sendable (Failure) -> NewFailure,
        onSuccess: @escaping @Sendable (Success) -> NewSuccess
    ) -> Effect<NewSuccess, NewFailure, Requirements> {
        Effect(raw: rawMapBoth(onFailure, onSuccess))
    }

    /// Recovers from a typed failure with the effect `handler` builds from it.
    public func `catch`<NewFailure: Error>(
        _ handler: @escaping @Sendable (Failure) -> Effect<Success, NewFailure, Requirements>
    ) -> Effect<Success, NewFailure, Requirements> {
        Effect(raw: rawCatch(handler))
    }

    /// Recovers from a typed failure that `predicate` accepts, as ``catch(_:)`` does; other
    /// failures pass through.
    public func catchIf(
        _ predicate: @escaping @Sendable (Failure) -> Bool,
        handler: @escaping @Sendable (Failure) -> Effect<Success, Failure, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawCatchIf(predicate, handler))
    }

    /// Recovers from any failure, defects and interruptions included, with the effect `handler`
    /// builds from the cause.
    public func catchCause<NewFailure: Error>(
        _ handler: @escaping @Sendable (Cause<Failure>) -> Effect<Success, NewFailure, Requirements>
    ) -> Effect<Success, NewFailure, Requirements> {
        Effect(raw: rawCatchCause(handler))
    }

    /// Recovers from a defect with the effect `handler` builds from it; other causes pass
    /// through.
    public func catchDefect(
        _ handler: @escaping @Sendable (Defect) -> Effect<Success, Failure, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawCatchDefect(handler))
    }

    /// Recovers from a typed failure by running `fallback`.
    public func orElse<NewFailure: Error>(
        _ fallback: @escaping @Sendable () -> Effect<Success, NewFailure, Requirements>
    ) -> Effect<Success, NewFailure, Requirements> {
        Effect(raw: rawOrElse(fallback))
    }

    /// Recovers from a typed failure by succeeding with `value`.
    public func orElseSucceed(
        _ value: @escaping @autoclosure @Sendable () -> Success
    ) -> Effect<Success, Never, Requirements> {
        Effect(raw: rawOrElse { Effect<Success, Never, Requirements>.sync(value) })
    }

    /// Runs the effect, turning a typed failure into a defect.
    public var orDie: Effect<Success, Never, Requirements> {
        Effect(raw: eraseToCoreEffect().orDie)
    }

    /// Runs the effect and succeeds with `()`, whether it succeeds or fails with a typed
    /// failure.
    public var ignore: Effect<Void, Never, Requirements> {
        Effect(raw: eraseToCoreEffect().asVoid.catch { _ in .void })
    }

    /// Runs the effect and succeeds with its value or typed failure as a `Result`.
    public var asResult: Effect<Result<Success, Failure>, Never, Requirements> {
        Effect(raw: rawAsResult)
    }

    /// Runs the effect and succeeds with its value, or `nil` when it fails with a typed failure.
    public var asOptional: Effect<Success?, Never, Requirements> {
        Effect(raw: rawAsOptional)
    }

    /// Runs the effect and succeeds with how it ended, as an ``Exit``; never fails.
    public var exit: Effect<Exit<Success, Failure>, Never, Requirements> {
        Effect(raw: rawExit)
    }

    /// Runs the effect, exposing its whole ``Cause`` as the typed failure.
    public var sandbox: Effect<Success, Cause<Failure>, Requirements> {
        Effect(raw: rawSandbox)
    }

    /// Runs an effect that fails with a ``Cause``, failing for that cause instead; the inverse of
    /// ``sandbox``.
    public func unsandbox<Inner: Error>() -> Effect<Success, Inner, Requirements>
    where Failure == Cause<Inner> {
        Effect(raw: rawUnsandbox(Inner.self))
    }

    /// Runs the effect body builds from a typed failure, then fails as before.
    public func tapError<Ignored>(
        _ body: @escaping @Sendable (Failure) -> Effect<Ignored, Failure, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawTapCause { cause in cause.firstError.map(body) })
    }

    /// Runs the effect `body` builds from the cause of any failure, then fails as before.
    public func tapCause<Ignored>(
        _ body: @escaping @Sendable (Cause<Failure>) -> Effect<Ignored, Failure, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawTapCause(body))
    }

    /// Runs the effect `body` builds from a defect, then fails as before.
    public func tapDefect<Ignored>(
        _ body: @escaping @Sendable (Defect) -> Effect<Ignored, Failure, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawTapCause { cause in cause.firstDefect.map(body) })
    }
}
