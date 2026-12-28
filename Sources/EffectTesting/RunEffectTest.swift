import CoreEffectTesting
public import Effect

/// Runs `effect` on a fresh, deterministic test runtime and returns its value once its fiber has
/// finished, for a Swift Testing `@Test`.
///
/// The runtime runs every fiber on a single-threaded ``TestExecutor``, with a ``TestClock`` at
/// the epoch, a ``TestRandom`` seeded with 0 and a ``TestLogger`` capturing every level. Nothing
/// is shared between runs, so tests can run in parallel.
///
/// Throws as `Effect.run` does: the effect's `Failure` when it fails with typed failures alone,
/// `CancellationError` when it is interrupted alone, and a `CauseError` carrying the whole cause
/// otherwise. Cancelling the calling task interrupts the fiber and still waits for its
/// finalizers.
public func runEffectTest<Body: Effectful>(_ effect: Body) async throws -> Body.Success
where Body.Success: Sendable, Body.Requirements == NoRequirements, Body.ScopeKind == Unscoped {
    let exit = await TestRuntime().runExit(effect.eraseToCoreEffect())
    return try Exit<Body.Success, Body.Failure>(core: exit).value()
}
