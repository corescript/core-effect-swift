extension FiberLoop {
    /// Where a driver picks up a fiber: at an instruction, or at an outcome a synchronous run of
    /// its loop already reached.
    enum Start: Sendable {
        case run(Instruction)
        case resume(Outcome)
    }

    /// Starts `fiber` running `effect`.
    ///
    /// With `startsImmediately`, the loop first runs on the calling thread until the fiber
    /// suspends or finishes, then hands over to the fiber's task; otherwise the task runs it from
    /// the start. A detached fiber's task is a detached Swift task.
    static func launch(
        _ effect: Effect,
        on fiber: Fiber,
        context: Context,
        interruptible: Bool,
        startsImmediately: Bool = false,
        detached: Bool = false
    ) {
        let loop = FiberLoop(fiber: fiber, context: context, interruptible: interruptible)
        guard startsImmediately else {
            spawn(loop, .run(.evaluate(effect)), detached: detached)
            return
        }
        let outcome = Fiber.$current.withValue(fiber) { loop.run(.evaluate(effect)) }
        if case .done(let exit) = outcome {
            fiber.complete(exit)
            return
        }
        spawn(loop, .resume(outcome), detached: detached)
    }

    /// Gives the loop to a Swift task that prefers the fiber's executor and drives it to the end.
    static func spawn(_ loop: sending FiberLoop, _ start: Start, detached: Bool) {
        let executor = loop.executor
        if detached {
            Task.detached(executorPreference: executor) { await loop.drive(start) }
        } else {
            Task(executorPreference: executor) { await loop.drive(start) }
        }
    }

    /// Runs the loop until the fiber is done, waiting at each suspension and yielding when the
    /// operation budget runs out, then publishes the fiber's exit.
    private func drive(_ start: Start) async {
        canYield = true
        await Fiber.$current.withValue(fiber) {
            var outcome =
                switch start {
                case .run(let instruction): run(instruction)
                case .resume(let outcome): outcome
                }
            while true {
                switch outcome {
                case .done(let exit):
                    fiber.complete(exit)
                    return
                case .suspended(let suspension):
                    let effect = await suspension.wait()
                    fiber.endSuspension()
                    outcome = run(.evaluate(effect), deliversFirst: suspension.isClaimed)
                case .yielded(let instruction):
                    await Task.yield()
                    outcome = run(instruction)
                }
            }
        }
    }
}
