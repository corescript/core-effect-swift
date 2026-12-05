import Synchronization

/// A pool of permits that fibers take before entering a region and release after it.
///
/// Waiting requests are served oldest first, though a request that does not fit in the free
/// permits lets a smaller one behind it through, as in Effect. A wait is interruptible; permits
/// granted to a waiter that is interrupted before it receives them go back to the pool.
public final class Semaphore: Sendable {
    struct State {
        var permits: Int
        var taken = 0
        var waiters = WaitQueue<Int>()
        var granted: [Int: Int] = [:]
        var wakeups = Wakeups()

        var free: Int { permits - taken }

        /// Grants permits to every waiting request that fits, oldest first.
        mutating func serveWaiters() {
            var index = 0
            while index < waiters.count {
                let waiter = waiters.waiters[index]
                guard waiter.request <= free else {
                    index += 1
                    continue
                }
                waiters.waiters.remove(at: index)
                taken += waiter.request
                granted[waiter.id] = waiter.request
                wakeups.grant(waiter.resume, id: waiter.id)
            }
        }

        mutating func release(_ count: Int) -> Int {
            taken -= count
            serveWaiters()
            return free
        }

        mutating func consume(_ id: Int) -> Int {
            guard let count = granted.removeValue(forKey: id) else {
                preconditionFailure("a semaphore waiter consumed permits it was not granted")
            }
            return count
        }

        mutating func cancel(_ id: Int) {
            if waiters.remove(id) != nil {
                serveWaiters()
            } else if let count = granted.removeValue(forKey: id) {
                _ = release(count)
            }
        }
    }

    let state: Mutex<State>

    /// Creates a semaphore with `permits` permits, all free.
    public init(permits: Int) {
        state = Mutex(State(permits: permits))
    }

    /// An effect that creates a semaphore with `permits` permits.
    public static func make(permits: Int) -> Effect {
        .sync { Semaphore(permits: permits) }
    }

    func update<Result: Sendable>(_ change: (inout State) -> Result) -> Result {
        let (result, wakeups) = state.withLock { state in
            let result = change(&state)
            return (result, state.wakeups.take())
        }
        wakeups.run { id in .sync { self.update { $0.consume(id) } } }
        return result
    }

    /// An effect that takes `count` permits, waiting interruptibly until they are free, and
    /// succeeds with `count`.
    public func take(_ count: Int) -> Effect {
        .admission(
            { resume in
                self.update { state in
                    if state.free >= count {
                        state.taken += count
                        return .ready(.succeed(count))
                    }
                    return .waiting(state.waiters.append(count, resume))
                }
            },
            cancel: { id in self.update { $0.cancel(id) } }
        )
    }

    /// An effect that takes `count` permits if they are free at once and succeeds with whether it
    /// did.
    public func takeIfAvailable(_ count: Int) -> Effect {
        .sync { self.update { $0.takeIfAvailable(count) } }
    }

    /// An effect that releases `count` permits, granting them to waiting requests, and succeeds
    /// with the number of permits then free.
    public func release(_ count: Int) -> Effect {
        .sync { self.update { $0.release(count) } }
    }

    /// An effect that releases every taken permit and succeeds with the number then free.
    public var releaseAll: Effect {
        .sync { self.update { $0.release($0.taken) } }
    }

    /// An effect that changes the number of permits to `permits`, granting any that become free.
    ///
    /// Shrinking below the permits taken makes new requests wait until enough are released.
    public func resize(permits: Int) -> Effect {
        .sync {
            self.update { state -> Void in
                state.permits = permits
                state.serveWaiters()
            }
        }
    }

    /// An effect that takes `count` permits, waiting interruptibly, and adds their release to the
    /// current scope; dies with a ``MissingServiceDefect`` outside a scope.
    public func takeScoped(_ count: Int) -> Effect {
        .uninterruptibleMask { restore in
            Effect.scope.flatMap { scope in
                let scope = try Box(scope).unbox(as: Scope.self)
                return restore(self.take(count)).flatMap { _ in
                    scope.addFinalizer(self.release(count).asVoid)
                }
            }
        }
    }

    /// Runs `effect` holding `count` permits.
    ///
    /// The wait for the permits is interruptible; once they are acquired, the acquisition
    /// completes uninterruptibly and the permits are released however `effect` ends.
    public func withPermits(_ count: Int, _ effect: Effect) -> Effect {
        .uninterruptibleMask { restore in
            restore(self.take(count)).flatMap { _ in
                restore(effect).ensuring(self.release(count))
            }
        }
    }

    /// Runs `effect` holding one permit, as ``withPermits(_:_:)`` does.
    public func withPermit(_ effect: Effect) -> Effect {
        withPermits(1, effect)
    }

    /// Runs `effect` holding `count` permits if they are free at once, succeeding with its value
    /// as an `Optional<Any>`; succeeds with `nil` without running it otherwise.
    public func withPermitsIfAvailable(_ count: Int, _ effect: Effect) -> Effect {
        .uninterruptibleMask { restore in
            .suspend {
                guard self.update({ $0.takeIfAvailable(count) }) else {
                    return .succeed(Any?.none as Any)
                }
                return restore(effect.map { Optional.some($0) as Any }).ensuring(
                    self.release(count)
                )
            }
        }
    }
}

extension Semaphore.State {
    fileprivate mutating func takeIfAvailable(_ count: Int) -> Bool {
        guard free >= count else { return false }
        taken += count
        return true
    }
}
