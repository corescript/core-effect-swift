import CoreEffect

extension Semaphore {
    /// A semaphore whose waiting requests are grouped by `Key`, with released permits handed out
    /// round-robin across the keys, as Effect's `PartitionedSemaphore`.
    ///
    /// A waiting request accumulates permits as they are released until it holds all it asked
    /// for, so a large request is never starved by small ones; interrupting it gives back what it
    /// had accumulated. A request for more permits than the semaphore has never completes.
    public final class Partitioned<Key: Hashable & Sendable>: Sendable {
        let raw: CoreEffect.Semaphore.Partitioned

        /// Creates a partitioned semaphore with `permits` permits, all free.
        public init(permits: Int) {
            raw = CoreEffect.Semaphore.Partitioned(permits: permits)
        }

        /// An effect that creates a partitioned semaphore with `permits` permits.
        public static func make(permits: Int) -> Effect<Partitioned, Never, NoRequirements> {
            .sync { Partitioned(permits: permits) }
        }

        /// The number of permits the semaphore has.
        public var capacity: Int { raw.capacity }

        /// An effect that succeeds with the number of free permits.
        public var available: Effect<Int, Never, NoRequirements> {
            typed(raw.available, as: Int.self)
        }

        /// An effect that takes `count` permits for `key`, waiting interruptibly until it holds
        /// them all.
        public func take(_ count: Int, forKey key: Key) -> Effect<Void, Never, NoRequirements> {
            Effect(raw: raw.take(count, forKey: key).asVoid)
        }

        /// An effect that releases `count` permits, handing them to waiting requests round-robin
        /// across keys, and succeeds with the number of permits then free.
        public func release(_ count: Int) -> Effect<Int, Never, NoRequirements> {
            typed(raw.release(count), as: Int.self)
        }

        /// Runs `effect` holding `count` permits taken for `key`.
        ///
        /// The wait is interruptible; once the permits are acquired, they are released however
        /// `effect` ends.
        public func withPermits<Body: Effectful>(
            _ count: Int,
            forKey key: Key,
            _ effect: Body
        ) -> Effect<Body.Success, Body.Failure, Body.Requirements>
        where Body.ScopeKind == Unscoped {
            Effect(raw: raw.withPermits(count, forKey: key, effect.eraseToCoreEffect()))
        }

        /// Runs the scoped `effect` holding `count` permits taken for `key`, as the unscoped
        /// overload does.
        public func withPermits<Body: Effectful>(
            _ count: Int,
            forKey key: Key,
            _ effect: Body
        ) -> ScopedEffect<Body.Success, Body.Failure, Body.Requirements>
        where Body.ScopeKind == Scoped {
            ScopedEffect(raw: raw.withPermits(count, forKey: key, effect.eraseToCoreEffect()))
        }

        /// Runs `effect` holding one permit taken for `key`.
        public func withPermit<Body: Effectful>(
            forKey key: Key,
            _ effect: Body
        ) -> Effect<Body.Success, Body.Failure, Body.Requirements>
        where Body.ScopeKind == Unscoped {
            withPermits(1, forKey: key, effect)
        }

        /// Runs the scoped `effect` holding one permit taken for `key`.
        public func withPermit<Body: Effectful>(
            forKey key: Key,
            _ effect: Body
        ) -> ScopedEffect<Body.Success, Body.Failure, Body.Requirements>
        where Body.ScopeKind == Scoped {
            withPermits(1, forKey: key, effect)
        }

        /// Runs `effect` holding `count` permits if they are free at once and succeeds with its
        /// value; succeeds with `nil` without running it otherwise.
        public func withPermitsIfAvailable<Body: Effectful>(
            _ count: Int,
            _ effect: Body
        ) -> Effect<Body.Success?, Body.Failure, Body.Requirements>
        where Body.ScopeKind == Unscoped {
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
}
