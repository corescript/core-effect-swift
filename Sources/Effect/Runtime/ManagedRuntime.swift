import CoreEffect

/// Runs effects with the services of a layer, built once on first use and released by
/// ``dispose()``.
///
/// The layer builds lazily, when the first run needs it, and only once: concurrent runs wait for
/// the same build, and its services, or its failure, serve every later run. A run accepts an
/// effect whose requirements are exactly `Out` or nothing, or, with the proof `{ $0 }`, any
/// requirements `Out` covers. Disposing interrupts the fibers the runtime started and waits for
/// them, then releases the layer's resources in reverse order of acquisition; later runs die
/// with a `RuntimeDisposedDefect`.
///
/// The proof closures are never called: `{ $0 }` type-checks exactly when `Out` covers the
/// effect's requirements.
public final class ManagedRuntime<Out, LayerFailure: Error>: Sendable {
    let raw: CoreEffect.ManagedRuntime

    /// Creates a runtime for the services `layer` builds, running its fibers on `executor`, or
    /// on Swift's global cooperative pool when it is `nil`.
    public init(
        layer: Layer<Out, LayerFailure, NoRequirements>,
        executor: (any TaskExecutor)? = nil
    ) {
        raw = CoreEffect.ManagedRuntime(layer: layer.raw, executor: executor)
    }

    /// Runs `effect`, which needs the runtime's services, on a new root fiber and returns its
    /// value once the fiber has finished.
    ///
    /// Throws the effect's or the layer's failure when the run fails with typed failures alone,
    /// `CancellationError` when it is interrupted alone, and a ``CauseError`` carrying the whole
    /// cause otherwise: a `CauseError<Body.Failure>` when the layer cannot fail, and a
    /// `CauseError<any Error>` when it can. Cancelling the calling task interrupts the fiber and
    /// still waits for its finalizers.
    public func run<Body: Effectful>(_ effect: Body) async throws -> Body.Success
    where Body.Success: Sendable, Body.Requirements == Out, Body.ScopeKind == Unscoped {
        try value(of: await raw.runExit(effect.eraseToCoreEffect()), for: effect)
    }

    /// Runs `effect`, which needs no services, as `run(_:)` runs one that needs the
    /// runtime's.
    @_disfavoredOverload
    public func run<Body: Effectful>(_ effect: Body) async throws -> Body.Success
    where Body.Success: Sendable, Body.Requirements == NoRequirements, Body.ScopeKind == Unscoped {
        try value(of: await raw.runExit(effect.eraseToCoreEffect()), for: effect)
    }

    /// Runs `effect`, whose requirements the runtime's services cover, as `run(_:)` runs one
    /// that needs them exactly; `proof` is never called.
    public func run<Body: Effectful>(
        _ effect: Body,
        _ proof: @Sendable (Out) -> Body.Requirements
    ) async throws -> Body.Success where Body.Success: Sendable, Body.ScopeKind == Unscoped {
        try value(of: await raw.runExit(effect.eraseToCoreEffect()), for: effect)
    }

    /// Runs `effect`, whose requirements the runtime's services cover, on a new root fiber and
    /// returns its ``Exit`` once the fiber has finished, finalizers included.
    ///
    /// The exit's failures are the effect's or the layer's. Cancelling the calling task
    /// interrupts the fiber and still waits for it; `proof` is never called.
    public func runExit<Body: Effectful>(
        _ effect: Body,
        _ proof: @Sendable (Out) -> Body.Requirements
    ) async -> Exit<Body.Success, any Error>
    where Body.Success: Sendable, Body.ScopeKind == Unscoped {
        Exit(raw: await raw.runExit(effect.eraseToCoreEffect()))
    }

    /// Runs `effect`, which needs the services of the runtime's infallible layer, on a new root
    /// fiber and returns its ``Exit`` once the fiber has finished.
    public func runExit<Body: Effectful>(_ effect: Body) async -> Exit<Body.Success, Body.Failure>
    where
        Body.Success: Sendable, Body.Requirements == Out, Body.ScopeKind == Unscoped,
        LayerFailure == Never
    {
        Exit(raw: await raw.runExit(effect.eraseToCoreEffect()))
    }

    /// Runs `effect`, which needs no services, on a new root fiber of the runtime, whose layer
    /// cannot fail, and returns its ``Exit``.
    @_disfavoredOverload
    public func runExit<Body: Effectful>(_ effect: Body) async -> Exit<Body.Success, Body.Failure>
    where
        Body.Success: Sendable, Body.Requirements == NoRequirements, Body.ScopeKind == Unscoped,
        LayerFailure == Never
    {
        Exit(raw: await raw.runExit(effect.eraseToCoreEffect()))
    }

    /// Starts `effect`, whose requirements the runtime's services cover, on a new root fiber and
    /// returns the fiber at once; disposing the runtime interrupts it.
    ///
    /// The fiber fails with the effect's or the layer's failures; `proof` is never called.
    public func fork<Body: Effectful>(
        _ effect: Body,
        _ proof: @Sendable (Out) -> Body.Requirements
    ) -> Fiber<Body.Success, any Error> where Body.Success: Sendable, Body.ScopeKind == Unscoped {
        Fiber(raw: raw.runFork(effect.eraseToCoreEffect()))
    }

    /// Starts `effect`, which needs the services of the runtime's infallible layer, on a new
    /// root fiber and returns the fiber at once; disposing the runtime interrupts it.
    public func fork<Body: Effectful>(_ effect: Body) -> Fiber<Body.Success, Body.Failure>
    where
        Body.Success: Sendable, Body.Requirements == Out, Body.ScopeKind == Unscoped,
        LayerFailure == Never
    {
        Fiber(raw: raw.runFork(effect.eraseToCoreEffect()))
    }

    /// Runs `effect`, whose requirements the runtime's services cover, synchronously on the
    /// calling thread, building the layer there if no run has, and returns its value, throwing
    /// as `run(_:)` does.
    ///
    /// An effect or layer build that reaches an asynchronous boundary cannot finish
    /// synchronously: the run fails with an `AsyncFiberDefect` defect. `proof` is never called.
    public func runSync<Body: Effectful>(
        _ effect: Body,
        _ proof: @Sendable (Out) -> Body.Requirements
    ) throws -> Body.Success where Body.ScopeKind == Unscoped {
        try value(of: raw.runSyncExit(effect.eraseToCoreEffect()), for: effect)
    }

    /// Runs `effect`, whose requirements the runtime's services cover, synchronously on the
    /// calling thread, as `runSync(_:_:)` does, and returns its ``Exit``; `proof` is never
    /// called.
    public func runSyncExit<Body: Effectful>(
        _ effect: Body,
        _ proof: @Sendable (Out) -> Body.Requirements
    ) -> Exit<Body.Success, any Error> where Body.ScopeKind == Unscoped {
        Exit(raw: raw.runSyncExit(effect.eraseToCoreEffect()))
    }

    /// Disposes the runtime and returns once the layer's resources are released.
    ///
    /// It interrupts every fiber the runtime started and waits for them, then closes the layer's
    /// scope, running its finalizers in reverse order of acquisition. A finalizer that fails has
    /// no caller to report to: the others still run.
    public func dispose() async {
        await raw.dispose()
    }

    /// An effect that disposes the runtime as ``dispose()`` does and succeeds once the layer's
    /// resources are released; it dies only if a finalizer does.
    ///
    /// Once started it runs uninterruptibly to the end. Disposing again while a disposal runs
    /// waits for it, except from inside that disposal or from a fiber the runtime started, which
    /// return at once.
    public var disposeEffect: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.disposeEffect)
    }

    /// The value of the erased `exit` of `effect`, or the error it fails with: typed by the
    /// effect's failure when the layer cannot fail, and by any error when it can.
    private func value<Body: Effectful>(of exit: RawExit, for effect: Body) throws -> Body.Success {
        guard LayerFailure.self == Never.self else {
            return try Exit<Body.Success, any Error>(raw: exit).value()
        }
        return try Exit<Body.Success, Body.Failure>(raw: exit).value()
    }
}
