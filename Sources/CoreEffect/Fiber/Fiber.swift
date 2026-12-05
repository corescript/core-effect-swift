import Synchronization

/// A running effect: a lightweight thread of execution backed by a Swift task.
///
/// A fiber's own run loop owns its continuation stack, context and interruptibility. What other
/// fibers and Swift tasks can touch, its outcome, observers, children, pending interruption and
/// current suspension, lives behind a mutex here.
public final class Fiber: Sendable {
    /// The fiber running the current Swift task, if any.
    @TaskLocal public static var current: Fiber?

    private static let ids = Atomic<Int>(0)

    /// The fiber's ID, unique and increasing in the order fibers are created.
    public let id: Int

    let state: Mutex<State>
    // Counts interruption requests, so the run loop notices a new one with a single atomic load.
    let interruptions = Atomic<Int>(0)

    struct State {
        var exit: Exit?
        var observers: [(id: Int, observer: @Sendable (Exit) -> Void)] = []
        var nextObserverID = 0
        var parent: Fiber?
        var children: [Int: Fiber] = [:]
        var interruptedCause: Cause?
        /// Whether the fiber asked to interrupt itself since its run loop last looked.
        var interruptedItself = false
        var suspension: (suspension: Suspension, interruptible: Bool)?
    }

    init(parent: Fiber?) {
        id = Fiber.ids.wrappingAdd(1, ordering: .relaxed).newValue
        state = Mutex(State(parent: parent))
    }

    /// The fiber's exit, or `nil` while it is running.
    public func poll() -> Exit? {
        state.withLock { $0.exit }
    }

    /// Calls `observer` with the fiber's exit once it is known, at once if it already is.
    ///
    /// Returns a function that removes the observer if it has not been called yet.
    @discardableResult
    public func addObserver(
        _ observer: @escaping @Sendable (Exit) -> Void
    ) -> @Sendable () -> Void {
        let registration = state.withLock { state -> (id: Int?, exit: Exit?) in
            if let exit = state.exit { return (nil, exit) }
            let id = state.nextObserverID
            state.nextObserverID += 1
            state.observers.append((id, observer))
            return (id, nil)
        }
        if let id = registration.id {
            return { self.removeObserver(id) }
        }
        if let exit = registration.exit { observer(exit) }
        return {}
    }

    private func removeObserver(_ id: Int) {
        state.withLock { state in state.observers.removeAll { $0.id == id } }
    }

    /// Waits for the fiber to finish, finalizers included, and returns its exit.
    ///
    /// This is the entry point for Swift code; it does not interrupt the fiber when the waiting
    /// task is cancelled.
    public func awaitExit() async -> Exit {
        await withCheckedContinuation { continuation in
            addObserver { exit in continuation.resume(returning: exit) }
        }
    }

    /// Requests interruption of the fiber by the fiber with ID `fiberID`, or by Swift task
    /// cancellation when `fiberID` is `nil`, and returns at once.
    ///
    /// A fiber suspended interruptibly is resumed with the interruption, which runs the wait's
    /// canceller. A fiber in an uninterruptible region keeps running until the region ends.
    public func interruptSync(as fiberID: Int?) {
        let fromItself = Fiber.current === self
        let target = state.withLock { state -> (Suspension, Cause)? in
            guard state.exit == nil else { return nil }
            let cause = (state.interruptedCause ?? .empty)
                .addingInterrupts(from: .interruption(fiberID: fiberID))
            state.interruptedCause = cause
            state.interruptedItself = state.interruptedItself || fromItself
            interruptions.add(1, ordering: .releasing)
            guard let active = state.suspension, active.interruptible else { return nil }
            return (active.suspension, cause)
        }
        guard let (suspension, cause) = target else { return }
        suspension.interrupt(with: Effect.failCause(cause))
    }
}
