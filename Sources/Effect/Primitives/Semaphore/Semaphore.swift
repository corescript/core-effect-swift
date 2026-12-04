import CoreEffect

/// A pool of permits that fibers take before entering a region and release after it.
///
/// Waiting requests are served oldest first, though a request that does not fit in the free
/// permits lets a smaller one behind it through, as in Effect. A wait is interruptible; permits
/// granted to a waiter that is interrupted before it receives them go back to the pool.
public final class Semaphore: Sendable {
    let raw: CoreEffect.Semaphore

    /// Creates a semaphore with `permits` permits, all free.
    public init(permits: Int) {
        raw = CoreEffect.Semaphore(permits: permits)
    }

    /// An effect that creates a semaphore with `permits` permits.
    public static func make(permits: Int) -> Effect<Semaphore, Never, NoRequirements> {
        .sync { Semaphore(permits: permits) }
    }

    /// An effect that takes `count` permits, waiting interruptibly until they are free, and
    /// succeeds with `count`.
    public func take(_ count: Int) -> Effect<Int, Never, NoRequirements> {
        typed(raw.take(count), as: Int.self)
    }

    /// An effect that takes `count` permits if they are free at once and succeeds with whether it
    /// did.
    public func takeIfAvailable(_ count: Int) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.takeIfAvailable(count), as: Bool.self)
    }

    /// A scoped effect that takes `count` permits, waiting interruptibly, and releases them when
    /// the scope closes.
    public func takeScoped(_ count: Int) -> ScopedEffect<Void, Never, NoRequirements> {
        ScopedEffect(raw: raw.takeScoped(count).asVoid)
    }

    /// An effect that releases `count` permits, granting them to waiting requests, and succeeds
    /// with the number of permits then free.
    public func release(_ count: Int) -> Effect<Int, Never, NoRequirements> {
        typed(raw.release(count), as: Int.self)
    }

    /// An effect that releases every taken permit and succeeds with the number then free.
    public var releaseAll: Effect<Int, Never, NoRequirements> {
        typed(raw.releaseAll, as: Int.self)
    }

    /// An effect that changes the number of permits to `permits`, granting any that become free.
    ///
    /// Shrinking below the permits taken makes new requests wait until enough are released.
    public func resize(permits: Int) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.resize(permits: permits).asVoid)
    }

    /// Runs `effect` holding `count` permits.
    ///
    /// The wait for the permits is interruptible; once they are acquired, the acquisition
    /// completes uninterruptibly and the permits are released however `effect` ends.
    public func withPermits<Body: Effectful>(
        _ count: Int,
        _ effect: Body
    ) -> Effect<Body.Success, Body.Failure, Body.Requirements> where Body.ScopeKind == Unscoped {
        Effect(raw: raw.withPermits(count, effect.eraseToCoreEffect()))
    }

    /// Runs the scoped `effect` holding `count` permits, as the unscoped overload does; the
    /// permits are released when `effect` ends, before the scope closes.
    public func withPermits<Body: Effectful>(
        _ count: Int,
        _ effect: Body
    ) -> ScopedEffect<Body.Success, Body.Failure, Body.Requirements>
    where Body.ScopeKind == Scoped {
        ScopedEffect(raw: raw.withPermits(count, effect.eraseToCoreEffect()))
    }

    /// Runs `effect` holding one permit, as ``withPermits(_:_:)`` does.
    public func withPermit<Body: Effectful>(
        _ effect: Body
    ) -> Effect<Body.Success, Body.Failure, Body.Requirements> where Body.ScopeKind == Unscoped {
        withPermits(1, effect)
    }

    /// Runs the scoped `effect` holding one permit, as ``withPermits(_:_:)`` does.
    public func withPermit<Body: Effectful>(
        _ effect: Body
    ) -> ScopedEffect<Body.Success, Body.Failure, Body.Requirements>
    where Body.ScopeKind == Scoped {
        withPermits(1, effect)
    }

    /// Runs `effect` holding `count` permits if they are free at once and succeeds with its value;
    /// succeeds with `nil` without running it otherwise.
    public func withPermitsIfAvailable<Body: Effectful>(
        _ count: Int,
        _ effect: Body
    ) -> Effect<Body.Success?, Body.Failure, Body.Requirements> where Body.ScopeKind == Unscoped {
        Effect(
            raw: raw.withPermitsIfAvailable(count, effect.eraseToCoreEffect())
                .map(typedOptional(Body.Success.self))
        )
    }

    /// Runs the scoped `effect` holding `count` permits if they are free at once, as the
    /// unscoped overload does.
    public func withPermitsIfAvailable<Body: Effectful>(
        _ count: Int,
        _ effect: Body
    ) -> ScopedEffect<Body.Success?, Body.Failure, Body.Requirements>
    where Body.ScopeKind == Scoped {
        ScopedEffect(
            raw: raw.withPermitsIfAvailable(count, effect.eraseToCoreEffect())
                .map(typedOptional(Body.Success.self))
        )
    }
}
