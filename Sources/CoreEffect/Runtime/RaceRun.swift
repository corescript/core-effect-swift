import Synchronization

/// Runs racers on interruptible fibers of their own with the caller's context, and resumes the
/// caller with the winner's outcome.
///
/// The losers are interrupted the moment the race is decided, and the caller, whether it won,
/// lost or was itself interrupted, waits for every racer before it continues, as in Effect.
final class RaceRun: Sendable {
    private struct State {
        var fibers: [Int: Fiber]
        var finished = 0
        var failures: [Cause.Reason] = []
        var decided = false
    }

    private let count: Int
    private let firstExitWins: Bool
    private let parentID: Int
    private let resume: @Sendable (Effect) -> Void
    private let state: Mutex<State>

    private init(
        fibers: [Fiber],
        firstExitWins: Bool,
        parentID: Int,
        resume: @escaping @Sendable (Effect) -> Void
    ) {
        count = fibers.count
        self.firstExitWins = firstExitWins
        self.parentID = parentID
        self.resume = resume
        let indexed = fibers.enumerated().map { ($0.offset, $0.element) }
        state = Mutex(State(fibers: Dictionary(uniqueKeysWithValues: indexed)))
    }

    static func effect(_ effects: [Effect], firstExitWins: Bool) -> Effect {
        guard !effects.isEmpty else { return .never }
        return Effect(
            .withLoop { loop in
                let context = loop.context
                let parentID = loop.fiber.id
                let fibers = effects.map { _ in Fiber(parent: nil) }
                let settled = Effect.callback { resume in
                    let run = RaceRun(
                        fibers: fibers,
                        firstExitWins: firstExitWins,
                        parentID: parentID,
                        resume: resume
                    )
                    for (index, fiber) in fibers.enumerated() {
                        FiberLoop.launch(
                            effects[index],
                            on: fiber,
                            context: context,
                            interruptible: true
                        )
                        fiber.addObserver { exit in run.record(exit, at: index) }
                    }
                    return nil
                }
                return settled.onExit { _ in
                    let running = fibers.filter { $0.poll() == nil }
                    return running.isEmpty ? .void : Fiber.interruptAll(running, as: parentID)
                }
            }
        )
    }

    private func record(_ exit: Exit, at index: Int) {
        let (result, losers) = state.withLock { state -> (Effect?, [Fiber]) in
            state.fibers[index] = nil
            state.finished += 1
            guard !state.decided else { return (nil, []) }
            if !firstExitWins, case .failure(let cause) = exit {
                state.failures.append(contentsOf: cause.reasons)
                guard state.finished == count else { return (nil, []) }
                state.decided = true
                return (.failCause(Cause(reasons: state.failures).electingDefects()), [])
            }
            state.decided = true
            return (Effect(exit: exit), Array(state.fibers.values))
        }
        guard let result else { return }
        resume(result)
        for loser in losers { loser.interruptSync(as: parentID) }
    }
}
