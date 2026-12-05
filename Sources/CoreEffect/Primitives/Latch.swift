import Synchronization

/// A gate fibers wait at until it opens.
///
/// Opening the latch lets every waiting fiber through and keeps it open for later ones until it
/// is closed again; ``release`` lets the current waiters through without opening it. Waiting is
/// interruptible.
public final class Latch: Sendable {
    private struct State {
        var isOpen: Bool
        var waiters = WaitQueue<Void>()
    }

    private let state: Mutex<State>

    /// Creates a latch, closed unless `isOpen`.
    public init(isOpen: Bool = false) {
        state = Mutex(State(isOpen: isOpen))
    }

    /// An effect that creates a latch, closed unless `isOpen`.
    public static func make(isOpen: Bool = false) -> Effect {
        .sync { Latch(isOpen: isOpen) }
    }

    /// Whether the latch is open, read at once.
    public var isOpen: Bool {
        state.withLock { $0.isOpen }
    }

    /// Opens the latch at once, letting every waiting fiber through; returns `false` if it was
    /// already open.
    public func openSync() -> Bool {
        let waiters = state.withLock { state -> [WaitQueue<Void>.Waiter]? in
            guard !state.isOpen else { return nil }
            state.isOpen = true
            return state.waiters.removeAll()
        }
        guard let waiters else { return false }
        for waiter in waiters { waiter.resume(.void) }
        return true
    }

    /// An effect that opens the latch, as ``openSync()`` does, and succeeds with whether it was
    /// closed.
    public var open: Effect {
        .sync { self.openSync() }
    }

    /// Closes the latch at once, so that later waiters wait; returns `false` if it was already
    /// closed.
    public func closeSync() -> Bool {
        state.withLock { state in
            defer { state.isOpen = false }
            return state.isOpen
        }
    }

    /// An effect that closes the latch, as ``closeSync()`` does, and succeeds with whether it was
    /// open.
    public var close: Effect {
        .sync { self.closeSync() }
    }

    /// An effect that lets the fibers waiting now through, leaving the latch closed, and succeeds
    /// with `true`; it succeeds with `false` when the latch is open.
    public var release: Effect {
        .sync {
            let waiters = self.state.withLock { state -> [WaitQueue<Void>.Waiter]? in
                state.isOpen ? nil : state.waiters.removeAll()
            }
            guard let waiters else { return false }
            for waiter in waiters { waiter.resume(.void) }
            return true
        }
    }

    /// An effect that waits, interruptibly, until the latch opens or is released.
    public var wait: Effect {
        .admission(
            { resume in
                self.state.withLock { state in
                    state.isOpen ? .ready(.void) : .waiting(state.waiters.append((), resume))
                }
            },
            cancel: { id in self.state.withLock { _ = $0.waiters.remove(id) } }
        )
    }

    /// Runs `effect` once the latch is open, waiting interruptibly until then.
    public func whenOpen(_ effect: Effect) -> Effect {
        wait.andThen(effect)
    }
}
