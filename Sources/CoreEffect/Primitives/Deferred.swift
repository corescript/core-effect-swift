import Synchronization

/// A cell completed once, with an effect that every fiber waiting on it then runs.
///
/// Completing it with an exit hands that outcome to every waiter; ``completeWith(_:)`` stores an
/// arbitrary effect, which each waiter runs on its own fiber, as in Effect.
public final class Deferred: Sendable {
    private struct State {
        var completion: Effect?
        var waiters: [(id: Int, resume: @Sendable (Effect) -> Void)] = []
        var nextWaiterID = 0
    }

    private let state = Mutex(State())

    /// Creates an uncompleted cell.
    public init() {}

    /// An effect that creates an uncompleted cell.
    public static func make() -> Effect {
        .sync { Deferred() }
    }

    /// An effect that waits until the cell is completed, then runs its completion.
    ///
    /// The wait is interruptible; an interrupted waiter is removed from the cell.
    public var awaitValue: Effect {
        .callback { resume in
            let registration = self.state.withLock { state -> (id: Int?, completion: Effect?) in
                if let completion = state.completion { return (nil, completion) }
                let id = state.nextWaiterID
                state.nextWaiterID += 1
                state.waiters.append((id, resume))
                return (id, nil)
            }
            if let completion = registration.completion {
                resume(completion)
                return nil
            }
            guard let id = registration.id else { return nil }
            return .sync { self.removeWaiter(id) }
        }
    }

    private func removeWaiter(_ id: Int) {
        state.withLock { state in state.waiters.removeAll { $0.id == id } }
    }

    /// The completion effect, read at once, or `nil` while the cell is uncompleted.
    public func pollSync() -> Effect? {
        state.withLock { $0.completion }
    }

    /// An effect that succeeds with the completion effect as an `Optional<Effect>`, `nil` while
    /// the cell is uncompleted.
    public var poll: Effect {
        .sync { self.pollSync() as Any }
    }

    /// An effect that succeeds with whether the cell is completed.
    public var isDone: Effect {
        .sync { self.pollSync() != nil }
    }

    /// Completes the cell with `effect` at once, resuming every waiter with it; returns `false`
    /// if the cell was already completed.
    public func completeWithSync(_ effect: Effect) -> Bool {
        let waiters = state.withLock { state -> [@Sendable (Effect) -> Void]? in
            guard state.completion == nil else { return nil }
            state.completion = effect
            defer { state.waiters = [] }
            return state.waiters.map(\.resume)
        }
        guard let waiters else { return false }
        for resume in waiters { resume(effect) }
        return true
    }

    /// Completes the cell with `exit` at once; returns `false` if it was already completed.
    public func completeSync(with exit: Exit) -> Bool {
        completeWithSync(Effect(exit: exit))
    }

    /// An effect that completes the cell with `effect`, which each waiter then runs, and succeeds
    /// with whether this completed it.
    public func completeWith(_ effect: Effect) -> Effect {
        .sync { self.completeWithSync(effect) }
    }

    /// An effect that completes the cell with `exit` and succeeds with whether this completed it.
    public func complete(with exit: Exit) -> Effect {
        .sync { self.completeSync(with: exit) }
    }

    /// An effect that runs `effect` and completes the cell with its exit; succeeds with `false`
    /// without running it if the cell is already completed.
    ///
    /// The completion happens even if the fiber is interrupted while `effect` runs.
    public func complete(running effect: Effect) -> Effect {
        .suspend {
            guard self.pollSync() == nil else { return .succeed(false) }
            return .uninterruptibleMask { restore in
                restore(effect).matchExit { exit in self.complete(with: exit) }
            }
        }
    }

    /// An effect that completes the cell with the value `value`.
    public func succeed(_ value: Any) -> Effect {
        complete(with: .succeed(value))
    }

    /// An effect that completes the cell with the typed failure `error`.
    public func fail(_ error: Any) -> Effect {
        complete(with: .fail(error))
    }

    /// An effect that completes the cell with a failure for `cause`.
    public func failCause(_ cause: Cause) -> Effect {
        complete(with: .failCause(cause))
    }

    /// An effect that completes the cell with the defect `defect`.
    public func die(_ defect: Any) -> Effect {
        complete(with: .die(defect))
    }

    /// An effect that completes the cell with an interruption by the current fiber.
    public var interrupt: Effect {
        .withFiber { fiber in self.interrupt(as: fiber.id) }
    }

    /// An effect that completes the cell with an interruption by the fiber with ID `fiberID`,
    /// or by Swift task cancellation when `fiberID` is `nil`.
    public func interrupt(as fiberID: Int?) -> Effect {
        complete(with: .interrupt(fiberID: fiberID))
    }
}
