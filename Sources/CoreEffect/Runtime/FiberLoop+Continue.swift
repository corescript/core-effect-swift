extension FiberLoop {
    enum Unwound {
        case next(Instruction)
        /// No frame handles the failure: the fiber ends with this cause.
        case exhausted(Cause)
    }

    /// Hands a success value to the frame popped from the stack.
    func resume(_ frame: Frame, with value: Box) -> Instruction {
        switch frame {
        case .flatMap(let transform):
            return attempt { .evaluate(try transform(value.value)) }
        case .map(let transform):
            return attempt { .succeed(Box(try transform(value.value))) }
        case .fold(_, let onSuccess):
            return attempt { .evaluate(try onSuccess(value.value)) }
        case .catchCause, .canceller:
            return .succeed(value)
        case .reifyExit:
            return .succeed(Box(Exit.success(value)))
        case .onExit(let finalizer, let keepsInterruptibility):
            if !keepsInterruptibility { enterUninterruptible() }
            return finalize(finalizer, .success(value))
        case .afterFinalizer(let exit):
            return Instruction(exit)
        case .setInterruptible(let restored):
            interruptible = restored
            if restored, fiber.isInterrupted { return .fail(fiber.interruptedCause) }
            return .succeed(value)
        case .restoreContext(let previous):
            setContext(previous)
            return .succeed(value)
        case .generator(let run):
            return advance(run, with: value.value)
        case .generatorUnwind(let run, let cause):
            return unwindGenerator(run, cause) { try $0.next(value.value) }
        }
    }

    /// Unwinds the stack with a failure to the frame that handles it.
    ///
    /// When the fiber is interrupted and interruptible, every recovery frame is skipped until a
    /// finalizer makes the fiber uninterruptible, the typed failures the skipped frames were
    /// meant for are dropped, and the interruption joins the cause, as in Effect.
    func unwind(_ cause: Cause) -> Unwound {
        var cause = cause
        var handler = popFailureHandler()
        if interruptible, fiber.isInterrupted {
            var skippedRecovery = false
            while let frame = handler, interruptible {
                skippedRecovery = skippedRecovery || frame.isRecovery
                handler = popFailureHandler()
            }
            if skippedRecovery { cause = cause.removingFailures() }
            cause = cause.addingInterrupts(from: fiber.interruptedCause)
        }
        guard let handler else { return .exhausted(cause) }
        return .next(handleFailure(handler, cause))
    }

    /// Pops frames until one that acts on a failure, applying the effect each popped frame has
    /// regardless of outcome: restoring interruptibility or context, or entering the
    /// uninterruptible region a finalizer runs in.
    private func popFailureHandler() -> Frame? {
        while let frame = stack.popLast() {
            switch frame {
            case .flatMap, .map:
                continue
            case .setInterruptible(let restored):
                interruptible = restored
            case .restoreContext(let previous):
                setContext(previous)
            case .onExit(_, let keepsInterruptibility):
                if !keepsInterruptibility { enterUninterruptible() }
                return frame
            case .canceller, .generator:
                enterUninterruptible()
                return frame
            case .fold, .catchCause, .reifyExit, .afterFinalizer, .generatorUnwind:
                return frame
            }
        }
        return nil
    }

    private func handleFailure(_ frame: Frame, _ cause: Cause) -> Instruction {
        switch frame {
        case .fold(let onFailure, _):
            return attempt { .evaluate(try onFailure(cause)) }
        case .catchCause(let handler):
            return attempt { .evaluate(try handler(cause)) }
        case .reifyExit:
            return .succeed(Box(Exit.failure(cause)))
        case .onExit(let finalizer, _):
            return finalize(finalizer, .failure(cause))
        case .afterFinalizer(.success):
            return .fail(cause)
        case .afterFinalizer(.failure(let original)):
            return .fail(Cause.combine(original, cause).electingDefects())
        case .canceller(let canceller):
            guard cause.hasInterrupts else { return .fail(cause) }
            stack.append(.afterFinalizer(.failure(cause)))
            return .evaluate(canceller)
        case .generator(let run):
            return unwindGenerator(run, cause) { try $0.return(()) }
        case .generatorUnwind(let run, let original):
            let combined = Cause.combine(original, cause).electingDefects()
            return unwindGenerator(run, combined) { try $0.return(()) }
        case .flatMap, .map, .setInterruptible, .restoreContext:
            return .fail(cause)
        }
    }

    /// Runs a finalizer for `exit`; a frame below then ends with `exit`, joined by the
    /// finalizer's own failure.
    private func finalize(
        _ finalizer: @Sendable (Exit) throws -> Effect,
        _ exit: Exit
    ) -> Instruction {
        let effect: Effect
        do {
            effect = try finalizer(exit)
        } catch {
            effect = .die(error)
        }
        stack.append(.afterFinalizer(exit))
        return .evaluate(effect)
    }
}
