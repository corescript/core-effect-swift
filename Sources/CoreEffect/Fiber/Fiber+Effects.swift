import Synchronization

extension Fiber {
    /// Waits for the fiber and succeeds with its ``Exit``; never fails.
    ///
    /// The wait is interruptible, and interrupting it stops only the wait, not the fiber.
    public var await: Effect {
        .callback { resume in
            let remove = self.addObserver { exit in resume(.succeed(exit)) }
            return .sync { remove() }
        }
    }

    /// Waits for the fiber and succeeds or fails exactly as it did.
    public var join: Effect {
        .callback { resume in
            let remove = self.addObserver { exit in resume(Effect(exit: exit)) }
            return .sync { remove() }
        }
    }

    /// Interrupts the fiber as the current fiber, waits until it has finished, finalizers
    /// included, and succeeds with its ``Exit``.
    public var interrupt: Effect {
        .withFiber { current in self.interrupt(as: current.id) }
    }

    /// Interrupts the fiber as the fiber with ID `fiberID`, or as Swift task cancellation when
    /// `fiberID` is `nil`, waits until it has finished and succeeds with its ``Exit``.
    public func interrupt(as fiberID: Int?) -> Effect {
        .suspend {
            self.interruptSync(as: fiberID)
            return self.await
        }
    }

    /// Interrupts the fiber as the current fiber without waiting for it to finish.
    public var interruptFork: Effect {
        .withFiber { current in
            self.interruptSync(as: current.id)
            return .void
        }
    }

    /// Waits for every fiber and succeeds with their exits, in order.
    public static func awaitAll(_ fibers: [Fiber]) -> Effect {
        .all(fibers.map(\.await))
    }

    /// Waits for every fiber and succeeds with their values, in order, or fails as the first of
    /// them to fail does, as soon as it does.
    public static func joinAll(_ fibers: [Fiber]) -> Effect {
        guard !fibers.isEmpty else { return .succeed([Any]()) }
        return .callback { resume in
            let join = JoinAll(count: fibers.count, resume: resume)
            let removals = fibers.enumerated().map { index, fiber in
                fiber.addObserver { exit in join.record(exit, at: index) }
            }
            return .sync {
                for remove in removals { remove() }
                return ()
            }
        }
    }

    /// Interrupts every fiber as the current fiber, then waits for all of them to finish.
    public static func interruptAll(_ fibers: [Fiber]) -> Effect {
        .withFiber { current in interruptAll(fibers, as: current.id) }
    }

    /// Interrupts every fiber as the fiber with ID `fiberID`, then waits for all of them.
    public static func interruptAll(_ fibers: [Fiber], as fiberID: Int?) -> Effect {
        .suspend {
            for fiber in fibers { fiber.interruptSync(as: fiberID) }
            return awaitAll(fibers).asVoid
        }
    }
}

/// Collects the values of joined fibers, resuming the joiner once with all of them or with the
/// first failure.
private final class JoinAll: Sendable {
    private struct State {
        var values: [Box?]
        var remaining: Int
        var finished = false
    }

    private let state: Mutex<State>
    private let resume: @Sendable (Effect) -> Void

    init(count: Int, resume: @escaping @Sendable (Effect) -> Void) {
        state = Mutex(State(values: Array(repeating: nil, count: count), remaining: count))
        self.resume = resume
    }

    func record(_ exit: Exit, at index: Int) {
        let result = state.withLock { state -> Effect? in
            guard !state.finished else { return nil }
            switch exit {
            case .failure:
                state.finished = true
                return Effect(exit: exit)
            case .success(let value):
                state.values[index] = value
                state.remaining -= 1
                guard state.remaining == 0 else { return nil }
                state.finished = true
                return .succeed(state.values.compactMap { $0?.value })
            }
        }
        if let result { resume(result) }
    }
}
