import Synchronization

/// One wait of a fiber at an asynchronous boundary, resumed exactly once.
///
/// Whoever resumes first wins: the callback's own resume, or an interruption that cancels the
/// wait. Later resumes are ignored, so a canceller racing a completion can never resume the fiber
/// twice. The fiber's driver either finds the resumption already there, without suspending its
/// task, or waits for it on a continuation that the resumption completes.
final class Suspension: Sendable {
    private enum State {
        case pending
        case resumed(Effect)
        case waiting(CheckedContinuation<Effect, Never>)
        case consumed
    }

    private let state = Mutex(State.pending)

    /// Resumes the fiber with `effect`, unless it was already resumed.
    func resume(_ effect: Effect) {
        let waiter = state.withLock { state -> CheckedContinuation<Effect, Never>? in
            switch state {
            case .pending:
                state = .resumed(effect)
                return nil
            case .waiting(let continuation):
                state = .consumed
                return continuation
            case .resumed, .consumed:
                return nil
            }
        }
        waiter?.resume(returning: effect)
    }

    /// The effect the fiber was resumed with, if it was resumed already; claims it.
    func takeIfResumed() -> Effect? {
        state.withLock { state in
            guard case .resumed(let effect) = state else { return nil }
            state = .consumed
            return effect
        }
    }

    /// Waits for the resumption and returns the effect to continue with.
    func wait() async -> Effect {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Effect? in
                if case .resumed(let effect) = state {
                    state = .consumed
                    return effect
                }
                state = .waiting(continuation)
                return nil
            }
            if let ready { continuation.resume(returning: ready) }
        }
    }
}
