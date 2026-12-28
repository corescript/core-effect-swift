extension FiberLoop {
    enum Evaluation {
        case next(Instruction)
        case suspend(Suspension)
        case yield
    }

    /// Interprets one instruction of an effect description.
    func evaluate(_ effect: Effect) -> Evaluation {
        let node = effect.node
        switch node.primitive {
        case .succeed(let value):
            return .next(.succeed(value))
        case .failCause(let cause):
            return .next(.fail(cause))
        case .sync(let body):
            return .next(attempt { .succeed(Box(try body())) })
        case .attempt(let body):
            do {
                return .next(.succeed(Box(try body())))
            } catch {
                return .next(.fail(.failure(error)))
            }
        case .suspend(let body):
            return .next(attempt { .evaluate(try body()) })
        case .withLoop(let body):
            return .next(attempt { .evaluate(try body(self)) })
        case .context:
            return .next(.succeed(Box(context)))
        case .callback(let register):
            return suspend { suspension in try register { suspension.resume($0) } }
        case .claimableCallback(let register):
            return suspend { suspension in try register(Waker(suspension: suspension)) }
        case .yieldNow:
            return canYield ? .yield : .next(.succeed(.void))
        case .generator(let makeGenerator):
            return .next(startGenerator(makeGenerator))
        case .uninterruptibleMask(let body):
            return .next(mask(body))
        default:
            return .next(push(node))
        }
    }

    /// Pushes the continuation of a composite instruction and continues with what it wraps.
    private func push(_ node: EffectNode) -> Instruction {
        switch node.primitive {
        case .flatMap(let transform):
            stack.append(.flatMap(transform))
        case .map(let transform):
            stack.append(.map(transform))
        case .fold(let onFailure, let onSuccess):
            stack.append(.fold(onFailure: onFailure, onSuccess: onSuccess))
        case .catchCause(let handler):
            stack.append(.catchCause(handler))
        case .exit:
            stack.append(.reifyExit)
        case .onExit(let finalizer, let keepsInterruptibility):
            stack.append(.onExit(finalizer, keepsInterruptibility: keepsInterruptibility))
        case .interruptibility(let interruptible):
            return setInterruptibility(interruptible, node.child)
        case .updateContext(let update):
            let previous = context
            do {
                setContext(try update(previous))
            } catch {
                return .fail(.defect(error))
            }
            stack.append(.restoreContext(previous))
        default:
            preconditionFailure("\(node.primitive) is not a composite instruction")
        }
        return .evaluate(node.child)
    }

    private func setInterruptibility(_ value: Bool, _ body: Effect) -> Instruction {
        guard interruptible != value else { return .evaluate(body) }
        interruptible = value
        stack.append(.setInterruptible(!value))
        if value, fiber.isInterrupted { return .fail(fiber.interruptedCause) }
        return .evaluate(body)
    }

    /// `restore` returns to the interruptibility the mask was entered with: inside an outer
    /// uninterruptible region it leaves the effect uninterruptible.
    private func mask(
        _ body: @Sendable (@escaping @Sendable (Effect) -> Effect) throws -> Effect
    ) -> Instruction {
        guard interruptible else { return attempt { .evaluate(try body { $0 }) } }
        interruptible = false
        stack.append(.setInterruptible(true))
        return attempt { .evaluate(try body { $0.interruptible }) }
    }

    /// Registers a callback and suspends until it, or an interruption, resumes the fiber.
    private func suspend(_ register: (Suspension) throws -> Effect?) -> Evaluation {
        let suspension = Suspension()
        let canceller: Effect?
        do {
            canceller = try register(suspension)
        } catch {
            return .next(.fail(.defect(error)))
        }
        // A resumption at registration runs in this step, so what the registration claimed
        // reaches the continuation: no canceller is in place to give it back.
        if let resumed = suspension.takeIfResumed() { return evaluate(resumed) }
        if let canceller { stack.append(.canceller(canceller)) }
        if let cause = fiber.beginSuspension(suspension, interruptible: interruptible) {
            suspension.interrupt(with: .failCause(cause))
        }
        return .suspend(suspension)
    }
}
