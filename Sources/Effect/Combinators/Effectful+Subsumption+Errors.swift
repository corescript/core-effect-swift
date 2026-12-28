import CoreEffect

// Error management and finalization with handlers and finalizers that need no services, as
// `Effectful+Subsumption.swift` describes.

extension Effectful where ScopeKind == Unscoped, Requirements: Sendable {
    /// `catch` with a handler that needs no services.
    @_disfavoredOverload
    public func `catch`<NewFailure: Error>(
        _ handler: @escaping @Sendable (Failure) -> Effect<Success, NewFailure, NoRequirements>
    ) -> Effect<Success, NewFailure, Requirements> {
        Effect(raw: rawCatch(handler))
    }

    /// `catchIf` with a handler that needs no services.
    @_disfavoredOverload
    public func catchIf(
        _ predicate: @escaping @Sendable (Failure) -> Bool,
        handler: @escaping @Sendable (Failure) -> Effect<Success, Failure, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawCatchIf(predicate, handler))
    }

    /// `catchCause` with a handler that needs no services.
    @_disfavoredOverload
    public func catchCause<NewFailure: Error>(
        _ handler:
            @escaping @Sendable (Cause<Failure>) -> Effect<Success, NewFailure, NoRequirements>
    ) -> Effect<Success, NewFailure, Requirements> {
        Effect(raw: rawCatchCause(handler))
    }

    /// `catchDefect` with a handler that needs no services.
    @_disfavoredOverload
    public func catchDefect(
        _ handler: @escaping @Sendable (Defect) -> Effect<Success, Failure, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawCatchDefect(handler))
    }

    /// `orElse` with a fallback that needs no services.
    @_disfavoredOverload
    public func orElse<NewFailure: Error>(
        _ fallback: @escaping @Sendable () -> Effect<Success, NewFailure, NoRequirements>
    ) -> Effect<Success, NewFailure, Requirements> {
        Effect(raw: rawOrElse(fallback))
    }

    /// `tapError` with an effect that needs no services.
    @_disfavoredOverload
    public func tapError<Ignored>(
        _ body: @escaping @Sendable (Failure) -> Effect<Ignored, Failure, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawTapCause { cause in cause.firstError.map(body) })
    }

    /// `tapCause` with an effect that needs no services.
    @_disfavoredOverload
    public func tapCause<Ignored>(
        _ body: @escaping @Sendable (Cause<Failure>) -> Effect<Ignored, Failure, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawTapCause(body))
    }

    /// `tapDefect` with an effect that needs no services.
    @_disfavoredOverload
    public func tapDefect<Ignored>(
        _ body: @escaping @Sendable (Defect) -> Effect<Ignored, Failure, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawTapCause { cause in cause.firstDefect.map(body) })
    }

    /// `ensuring` with a finalizer that needs no services.
    @_disfavoredOverload
    public func ensuring(
        _ finalizer: Effect<Void, Never, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().ensuring(finalizer.raw))
    }

    /// `onExit` with a finalizer that needs no services.
    @_disfavoredOverload
    public func onExit(
        _ cleanup:
            @escaping @Sendable (Exit<Success, Failure>) -> Effect<Void, Never, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawOnExit(cleanup))
    }

    /// `onInterrupt` with a finalizer that needs no services.
    @_disfavoredOverload
    public func onInterrupt(
        _ cleanup: @escaping @Sendable (Set<Int>) -> Effect<Void, Never, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawOnInterrupt(cleanup))
    }

    /// `onError` with a finalizer that needs no services.
    @_disfavoredOverload
    public func onError(
        _ cleanup: @escaping @Sendable (Cause<Failure>) -> Effect<Void, Never, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawOnError(cleanup))
    }
}

extension Effectful where ScopeKind == Scoped, Requirements: Sendable {
    /// `catch` with a scoped handler that needs no services.
    @_disfavoredOverload
    public func `catch`<NewFailure: Error>(
        _ handler:
            @escaping @Sendable (Failure) -> ScopedEffect<Success, NewFailure, NoRequirements>
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: rawCatch(handler))
    }

    /// `catch` with a handler that needs no services.
    @_disfavoredOverload
    public func `catch`<NewFailure: Error>(
        _ handler: @escaping @Sendable (Failure) -> Effect<Success, NewFailure, NoRequirements>
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: rawCatch(handler))
    }

    /// `catchIf` with a scoped handler that needs no services.
    @_disfavoredOverload
    public func catchIf(
        _ predicate: @escaping @Sendable (Failure) -> Bool,
        handler: @escaping @Sendable (Failure) -> ScopedEffect<Success, Failure, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawCatchIf(predicate, handler))
    }

    /// `catchCause` with a scoped handler that needs no services.
    @_disfavoredOverload
    public func catchCause<NewFailure: Error>(
        _ handler:
            @escaping @Sendable (Cause<Failure>) -> ScopedEffect<
                Success, NewFailure, NoRequirements
            >
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: rawCatchCause(handler))
    }

    /// `catchDefect` with a scoped handler that needs no services.
    @_disfavoredOverload
    public func catchDefect(
        _ handler: @escaping @Sendable (Defect) -> ScopedEffect<Success, Failure, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawCatchDefect(handler))
    }

    /// `orElse` with a scoped fallback that needs no services.
    @_disfavoredOverload
    public func orElse<NewFailure: Error>(
        _ fallback: @escaping @Sendable () -> ScopedEffect<Success, NewFailure, NoRequirements>
    ) -> ScopedEffect<Success, NewFailure, Requirements> {
        ScopedEffect(raw: rawOrElse(fallback))
    }

    /// `tapError` with an effect that needs no services.
    @_disfavoredOverload
    public func tapError<Ignored>(
        _ body: @escaping @Sendable (Failure) -> Effect<Ignored, Failure, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTapCause { cause in cause.firstError.map(body) })
    }

    /// `tapCause` with an effect that needs no services.
    @_disfavoredOverload
    public func tapCause<Ignored>(
        _ body: @escaping @Sendable (Cause<Failure>) -> Effect<Ignored, Failure, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTapCause(body))
    }

    /// `tapDefect` with an effect that needs no services.
    @_disfavoredOverload
    public func tapDefect<Ignored>(
        _ body: @escaping @Sendable (Defect) -> Effect<Ignored, Failure, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawTapCause { cause in cause.firstDefect.map(body) })
    }

    /// `ensuring` with a finalizer that needs no services.
    @_disfavoredOverload
    public func ensuring(
        _ finalizer: Effect<Void, Never, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().ensuring(finalizer.raw))
    }

    /// `onExit` with a finalizer that needs no services.
    @_disfavoredOverload
    public func onExit(
        _ cleanup:
            @escaping @Sendable (Exit<Success, Failure>) -> Effect<Void, Never, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawOnExit(cleanup))
    }

    /// `onInterrupt` with a finalizer that needs no services.
    @_disfavoredOverload
    public func onInterrupt(
        _ cleanup: @escaping @Sendable (Set<Int>) -> Effect<Void, Never, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawOnInterrupt(cleanup))
    }

    /// `onError` with a finalizer that needs no services.
    @_disfavoredOverload
    public func onError(
        _ cleanup: @escaping @Sendable (Cause<Failure>) -> Effect<Void, Never, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawOnError(cleanup))
    }
}
