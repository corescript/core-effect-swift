import Synchronization

/// Runs effects built by index on fibers of their own, at most `limit` at once, collecting their
/// values in input order.
///
/// The fibers inherit the caller's context and interruptibility but are not its children: the
/// caller waits for them itself. The first failure interrupts the fibers still running, and once
/// all have finished the caller fails with that cause, joined by any other failure that was not
/// the interruption. Interrupting the caller interrupts them all and waits for them.
final class ConcurrentRun: Sendable {
    private struct State {
        var nextIndex = 0
        var running: [Int: Fiber] = [:]
        var values: [Box?]
        var failure: Cause?
        var stopped = false
        var launchQueue: [(index: Int, fiber: Fiber)] = []
        var launching = false
    }

    private let count: Int
    private let limit: Int
    private let discard: Bool
    private let make: @Sendable (Int) throws -> Effect
    private let context: Context
    private let interruptible: Bool
    private let parentID: Int
    private let resume: @Sendable (Effect) -> Void
    private let state: Mutex<State>

    static func effect(
        count: Int,
        limit: Int,
        discard: Bool,
        make: @escaping @Sendable (Int) throws -> Effect
    ) -> Effect {
        Effect(
            .withLoop { loop in
                let context = loop.context
                let interruptible = loop.interruptible
                let parentID = loop.fiber.id
                return .callback { resume in
                    let run = ConcurrentRun(
                        count: count,
                        limit: limit,
                        discard: discard,
                        make: make,
                        context: context,
                        interruptible: interruptible,
                        parentID: parentID,
                        resume: resume
                    )
                    run.schedule(run.state.withLock { run.claimSlots(&$0) })
                    return .suspend { run.cancel() }
                }
            }
        )
    }

    private init(
        count: Int,
        limit: Int,
        discard: Bool,
        make: @escaping @Sendable (Int) throws -> Effect,
        context: Context,
        interruptible: Bool,
        parentID: Int,
        resume: @escaping @Sendable (Effect) -> Void
    ) {
        self.count = count
        self.limit = limit
        self.discard = discard
        self.make = make
        self.context = context
        self.interruptible = interruptible
        self.parentID = parentID
        self.resume = resume
        state = Mutex(State(values: Array(repeating: nil, count: discard ? 0 : count)))
    }

    /// Creates fibers for the free slots and registers them as running.
    private func claimSlots(_ state: inout State) -> [(index: Int, fiber: Fiber)] {
        var claimed: [(index: Int, fiber: Fiber)] = []
        while !state.stopped, state.failure == nil, state.nextIndex < count,
            state.running.count < limit
        {
            let fiber = Fiber(parent: nil)
            state.running[state.nextIndex] = fiber
            claimed.append((state.nextIndex, fiber))
            state.nextIndex += 1
        }
        return claimed
    }

    /// Launches claimed fibers one at a time.
    ///
    /// An observer that fires while this loop runs only queues its follow-up launches, so a fiber
    /// that finishes at once never nests a launch.
    private func schedule(_ claimed: [(index: Int, fiber: Fiber)]) {
        let drains = state.withLock { state in
            state.launchQueue.append(contentsOf: claimed)
            guard !state.launching else { return false }
            state.launching = true
            return true
        }
        guard drains else { return }
        while let next = nextLaunch() {
            launch(next.index, on: next.fiber)
        }
    }

    private func nextLaunch() -> (index: Int, fiber: Fiber)? {
        state.withLock { state in
            guard !state.launchQueue.isEmpty else {
                state.launching = false
                return nil
            }
            return state.launchQueue.removeFirst()
        }
    }

    private func launch(_ index: Int, on fiber: Fiber) {
        let effect: Effect
        do {
            effect = try make(index)
        } catch {
            effect = .die(error)
        }
        FiberLoop.launch(effect, on: fiber, context: context, interruptible: interruptible)
        fiber.addObserver { exit in self.record(exit, at: index) }
    }

    private func record(_ exit: Exit, at index: Int) {
        var losers: [Fiber] = []
        var finished: Effect?
        let claimed = state.withLock { state -> [(index: Int, fiber: Fiber)] in
            state.running[index] = nil
            switch exit {
            case .success(let value):
                if !discard, state.failure == nil { state.values[index] = value }
            case .failure(let cause) where state.failure == nil && !state.stopped:
                state.failure = cause
                losers = Array(state.running.values)
            case .failure(let cause):
                state.failure = ConcurrentRun.joining(state.failure, cause)
            }
            let claimed = claimSlots(&state)
            if state.running.isEmpty, claimed.isEmpty, !state.stopped {
                state.stopped = true
                finished = outcome(state)
            }
            return claimed
        }
        for loser in losers { loser.interruptSync(as: parentID) }
        schedule(claimed)
        if let finished { resume(finished) }
    }

    /// Adds what a fiber that failed after the first failure, or after cancellation, contributes:
    /// everything but the interruption that stopped it.
    private static func joining(_ failure: Cause?, _ cause: Cause) -> Cause? {
        let reasons = cause.reasons.filter { !$0.isInterruption }
        guard !reasons.isEmpty else { return failure }
        guard let failure else { return Cause(reasons: reasons) }
        return Cause.combine(failure, Cause(reasons: reasons)).electingDefects()
    }

    private func outcome(_ state: State) -> Effect {
        if let failure = state.failure { return .failCause(failure) }
        if discard { return .void }
        return .succeed(state.values.compactMap { $0?.value })
    }

    /// The canceller: stops launching, interrupts the running fibers and waits for them, then
    /// fails with whatever failed before or while they stopped, if anything did.
    private func cancel() -> Effect {
        let running = state.withLock { state in
            state.stopped = true
            return Array(state.running.values)
        }
        return Fiber.interruptAll(running, as: parentID).andThen(
            .suspend {
                guard let failure = self.state.withLock({ $0.failure }) else { return .void }
                return .failCause(failure)
            }
        )
    }
}
