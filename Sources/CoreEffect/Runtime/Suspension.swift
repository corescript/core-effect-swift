import Synchronization

/// One wait of a fiber at an asynchronous boundary, resumed exactly once.
///
/// Whoever resumes first wins: the callback's own resume, or an interruption that cancels the
/// wait. Later resumes are ignored, so a canceller racing a completion can never resume the fiber
/// twice. The fiber's driver either finds the resumption already there, without suspending its
/// task, or waits for it on a continuation that the resumption completes.
///
/// A primitive can first *claim* the wait, as it decides under its own lock to act on it: from
/// then on only the primitive resumes it, and its resumption reaches the fiber's continuation
/// even if the fiber is interrupted meanwhile, as when Effect resumes a fiber synchronously.
final class Suspension: Sendable {
    private enum Phase {
        case pending
        case resumed(Effect)
        case waiting(CheckedContinuation<Effect, Never>)
        case consumed
    }

    private struct State {
        var phase = Phase.pending
        var isClaimed = false

        var isWaiting: Bool {
            switch phase {
            case .pending, .waiting: true
            case .resumed, .consumed: false
            }
        }
    }

    private let state = Mutex(State())

    /// Resumes the fiber with `effect`, unless it was already resumed.
    func resume(_ effect: Effect) {
        resume(effect, byInterruption: false)
    }

    /// Resumes the fiber with the interruption `effect`, unless it was already resumed or a
    /// primitive claimed the wait.
    func interrupt(with effect: Effect) {
        resume(effect, byInterruption: true)
    }

    private func resume(_ effect: Effect, byInterruption: Bool) {
        let waiter = state.withLock { state -> CheckedContinuation<Effect, Never>? in
            if byInterruption, state.isClaimed { return nil }
            switch state.phase {
            case .pending:
                state.phase = .resumed(effect)
                return nil
            case .waiting(let continuation):
                state.phase = .consumed
                return continuation
            case .resumed, .consumed:
                return nil
            }
        }
        waiter?.resume(returning: effect)
    }

    /// Reserves the resumption for the caller, so that an interruption no longer ends the wait;
    /// returns `false` when the wait has already been resumed.
    func claim() -> Bool {
        state.withLock { state in
            guard state.isWaiting else { return false }
            state.isClaimed = true
            return true
        }
    }

    /// Whether the wait has not been resumed yet.
    var isWaiting: Bool {
        state.withLock { $0.isWaiting }
    }

    /// Whether a primitive claimed the wait.
    var isClaimed: Bool {
        state.withLock { $0.isClaimed }
    }

    /// The effect the fiber was resumed with, if it was resumed already; claims it.
    func takeIfResumed() -> Effect? {
        state.withLock { state in
            guard case .resumed(let effect) = state.phase else { return nil }
            state.phase = .consumed
            return effect
        }
    }

    /// Waits for the resumption and returns the effect to continue with.
    func wait() async -> Effect {
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Effect? in
                if case .resumed(let effect) = state.phase {
                    state.phase = .consumed
                    return effect
                }
                state.phase = .waiting(continuation)
                return nil
            }
            if let ready { continuation.resume(returning: ready) }
        }
    }
}

/// A fiber's wait as a primitive holds it: the primitive resumes the fiber with it, and may
/// first claim it so that an interruption no longer ends the wait (see ``Suspension``).
struct Waker: Sendable {
    let suspension: Suspension

    func resume(_ effect: Effect) {
        suspension.resume(effect)
    }

    /// Claims the wait; `false` when an interruption, or the primitive, already resumed it.
    func claim() -> Bool {
        suspension.claim()
    }

    /// Whether the fiber still waits: neither an interruption nor the primitive resumed it.
    var isWaiting: Bool {
        suspension.isWaiting
    }
}
