import Synchronization

extension Semaphore {
    /// A semaphore whose waiting requests are grouped by key, with released permits handed out
    /// round-robin across the keys, as Effect's `PartitionedSemaphore`.
    ///
    /// A waiting request accumulates permits as they are released until it holds all it asked
    /// for, so a large request is never starved by small ones; interrupting it gives back what it
    /// had accumulated. A request for more permits than the semaphore has never completes.
    public final class Partitioned: Sendable {
        /// The number of permits the semaphore has.
        public let capacity: Int

        let state: Mutex<PartitionedState>

        /// Creates a partitioned semaphore with `permits` permits, all free.
        public init(permits: Int) {
            capacity = max(0, permits)
            state = Mutex(PartitionedState(capacity: capacity))
        }

        /// An effect that creates a partitioned semaphore with `permits` permits.
        public static func make(permits: Int) -> Effect {
            .sync { Partitioned(permits: permits) }
        }

        func update<Result: Sendable>(_ change: (inout PartitionedState) -> Result) -> Result {
            let (result, wakeups) = state.withLock { state in
                let result = change(&state)
                return (result, state.wakeups.take())
            }
            wakeups.run { id in .sync { self.update { $0.consume(id) } } }
            return result
        }

        /// An effect that succeeds with the number of free permits.
        public var available: Effect {
            .sync { self.update { $0.available } }
        }

        /// An effect that takes `count` permits for `key`, waiting interruptibly until it holds
        /// them all.
        public func take(_ count: Int, forKey key: some Hashable & Sendable) -> Effect {
            guard count > 0 else { return .void }
            guard count <= capacity else { return .never }
            return .admission(
                { resume in
                    self.update { state in
                        guard let id = state.take(count, forKey: AnyHashable(key), resume) else {
                            return .ready(.void)
                        }
                        return .waiting(id)
                    }
                },
                cancel: { id in self.update { $0.cancel(id) } }
            )
        }

        /// An effect that releases `count` permits, handing them to waiting requests round-robin
        /// across keys, and succeeds with the number of permits then free.
        public func release(_ count: Int) -> Effect {
            .sync { self.update { $0.release(count) } }
        }

        /// Runs `effect` holding `count` permits taken for `key`.
        ///
        /// The wait is interruptible; once the permits are acquired, they are released however
        /// `effect` ends.
        public func withPermits(
            _ count: Int,
            forKey key: some Hashable & Sendable,
            _ effect: Effect
        ) -> Effect {
            guard count > 0 else { return effect }
            return .uninterruptibleMask { restore in
                restore(self.take(count, forKey: key)).flatMap { _ in
                    restore(effect).ensuring(self.release(count))
                }
            }
        }

        /// Runs `effect` holding one permit taken for `key`.
        public func withPermit(forKey key: some Hashable & Sendable, _ effect: Effect) -> Effect {
            withPermits(1, forKey: key, effect)
        }

        /// Runs `effect` holding `count` permits if they are free at once, succeeding with its
        /// value as an `Optional<Any>`; succeeds with `nil` without running it otherwise.
        public func withPermitsIfAvailable(_ count: Int, _ effect: Effect) -> Effect {
            guard count > 0 else { return effect.map { Optional.some($0) as Any } }
            return .uninterruptibleMask { restore in
                .suspend {
                    guard self.update({ $0.takeIfAvailable(count) }) else {
                        return .succeed(Any?.none as Any)
                    }
                    return restore(effect.map { Optional.some($0) as Any })
                        .ensuring(self.release(count))
                }
            }
        }
    }
}
