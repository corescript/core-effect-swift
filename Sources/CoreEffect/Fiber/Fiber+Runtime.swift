import Synchronization

// The cross-fiber state the run loop reads and writes. Each operation takes the fiber's mutex
// once; none calls out to other code while holding it.
extension Fiber {
    /// How many interruptions the fiber has received; the run loop compares it with what it saw.
    var interruptionCount: Int {
        interruptions.load(ordering: .acquiring)
    }

    /// Whether the fiber has ever been asked to interrupt.
    var isInterrupted: Bool { interruptionCount > 0 }

    /// The interruptions requested so far, as one cause.
    var interruptedCause: Cause {
        state.withLock { $0.interruptedCause } ?? .empty
    }

    /// Whether the fiber asked to interrupt itself since the last call, which clears it.
    func takeSelfInterruption() -> Bool {
        state.withLock { state in
            defer { state.interruptedItself = false }
            return state.interruptedItself
        }
    }

    func addChild(_ child: Fiber) {
        state.withLock { $0.children[child.id] = child }
    }

    private func removeChild(_ child: Fiber) {
        state.withLock { _ = $0.children.removeValue(forKey: child.id) }
    }

    /// The supervised children that have not finished, oldest first.
    var liveChildren: [Fiber] {
        let children = state.withLock { Array($0.children.values) }
        return children.filter { $0.poll() == nil }.sorted { $0.id < $1.id }
    }

    /// Publishes the wait the fiber is about to suspend on, so an interruption can resume it.
    ///
    /// Returns the pending interruption instead when the wait is interruptible and the fiber is
    /// already interrupted; the caller then resumes the wait with it.
    func beginSuspension(_ suspension: Suspension, interruptible: Bool) -> Cause? {
        state.withLock { state in
            if interruptible, let cause = state.interruptedCause { return cause }
            state.suspension = (suspension, interruptible)
            return nil
        }
    }

    func endSuspension() {
        state.withLock { $0.suspension = nil }
    }

    /// Publishes the fiber's exit: detaches it from its parent, then notifies every observer.
    func complete(_ exit: Exit) {
        let (observers, parent) = state.withLock { state in
            state.exit = exit
            state.suspension = nil
            state.children = [:]
            defer {
                state.observers = []
                state.parent = nil
            }
            return (state.observers, state.parent)
        }
        parent?.removeChild(self)
        for registration in observers { registration.observer(exit) }
    }
}
