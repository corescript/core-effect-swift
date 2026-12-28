import CoreEffect

// The entry points accept only unscoped effects that need nothing: an effect with requirements
// must be provided first, which is what makes running an unprovided effect a compile error.
// `Effect.run(effect)` binds this extension's `Effect<Never, Never, NoRequirements>`, as
// `Task.sleep` binds `Task<Never, Never>`.
//
// Each entry point takes an `Effect` and, disfavored, any unscoped `Effectful`. The `Effect`
// overload is what gives a clear diagnostic for an unprovided effect: Swift 6.4 cannot produce
// one for the generic overload's `Requirements == NoRequirements` when the requirements are a
// protocol composition.

extension Effect where Success == Never, Failure == Never, Requirements == NoRequirements {
    /// Runs `effect` on a new root fiber and returns its value once the fiber has finished.
    ///
    /// Throws the effect's `Failure` when it fails with typed failures alone,
    /// `CancellationError` when it is interrupted alone, and a ``CauseError`` carrying the whole
    /// cause otherwise. Cancelling the calling task interrupts the fiber and still waits for its
    /// finalizers.
    public static func run<Value: Sendable, EffectFailure: Swift.Error>(
        _ effect: Effect<Value, EffectFailure, NoRequirements>
    ) async throws -> Value {
        try await runExit(effect).value()
    }

    /// Runs the custom effect `effect` as `run` runs an ``Effect``.
    @_disfavoredOverload
    public static func run<Body: Effectful>(_ effect: Body) async throws -> Body.Success
    where
        Body.Success: Sendable, Body.Requirements == NoRequirements, Body.ScopeKind == Unscoped
    {
        try await runExit(effect).value()
    }

    /// Runs `effect` on a new root fiber and returns its ``Exit`` once the fiber has finished,
    /// finalizers included.
    ///
    /// Cancelling the calling task interrupts the fiber, as Swift task cancellation, and still
    /// waits for it.
    public static func runExit<Value: Sendable, EffectFailure: Swift.Error>(
        _ effect: Effect<Value, EffectFailure, NoRequirements>
    ) async -> Exit<Value, EffectFailure> {
        Exit(raw: await RawEffect.runExit(effect.raw))
    }

    /// Runs the custom effect `effect` and returns its ``Exit``.
    @_disfavoredOverload
    public static func runExit<Body: Effectful>(
        _ effect: Body
    ) async -> Exit<Body.Success, Body.Failure>
    where
        Body.Success: Sendable, Body.Requirements == NoRequirements, Body.ScopeKind == Unscoped
    {
        Exit(raw: await RawEffect.runExit(effect.eraseToCoreEffect()))
    }

    /// Starts `effect` on a new root fiber and returns the fiber at once.
    public static func fork<Value: Sendable, EffectFailure: Swift.Error>(
        _ effect: Effect<Value, EffectFailure, NoRequirements>
    ) -> Fiber<Value, EffectFailure> {
        Fiber(raw: RawEffect.runFork(effect.raw))
    }

    /// Starts the custom effect `effect` on a new root fiber and returns the fiber at once.
    @_disfavoredOverload
    public static func fork<Body: Effectful>(_ effect: Body) -> Fiber<Body.Success, Body.Failure>
    where
        Body.Success: Sendable, Body.Requirements == NoRequirements, Body.ScopeKind == Unscoped
    {
        Fiber(raw: RawEffect.runFork(effect.eraseToCoreEffect()))
    }

    /// Runs `effect` synchronously on the calling thread and returns its value, throwing as
    /// `run` does.
    ///
    /// An effect that reaches an asynchronous boundary cannot finish synchronously: the run
    /// fails with an `AsyncFiberDefect` defect.
    public static func runSync<Value, EffectFailure: Swift.Error>(
        _ effect: Effect<Value, EffectFailure, NoRequirements>
    ) throws -> Value {
        try runSyncExit(effect).value()
    }

    /// Runs the custom effect `effect` synchronously and returns its value.
    @_disfavoredOverload
    public static func runSync<Body: Effectful>(_ effect: Body) throws -> Body.Success
    where Body.Requirements == NoRequirements, Body.ScopeKind == Unscoped {
        try runSyncExit(effect).value()
    }

    /// Runs `effect` synchronously on the calling thread and returns its ``Exit``.
    public static func runSyncExit<Value, EffectFailure: Swift.Error>(
        _ effect: Effect<Value, EffectFailure, NoRequirements>
    ) -> Exit<Value, EffectFailure> {
        Exit(raw: RawEffect.runSyncExit(effect.raw))
    }

    /// Runs the custom effect `effect` synchronously and returns its ``Exit``.
    @_disfavoredOverload
    public static func runSyncExit<Body: Effectful>(
        _ effect: Body
    ) -> Exit<Body.Success, Body.Failure>
    where Body.Requirements == NoRequirements, Body.ScopeKind == Unscoped {
        Exit(raw: RawEffect.runSyncExit(effect.eraseToCoreEffect()))
    }
}
