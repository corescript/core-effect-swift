/// The run loop of one fiber, with the state only that fiber's loop touches.
///
/// The loop is a synchronous trampoline over an explicit stack of ``Frame``s: evaluating an
/// effect pushes the continuations it needs and returns the next instruction, so arbitrarily long
/// chains run in constant call-stack depth. It stops only at a real suspension, at the yield the
/// operation budget forces, or when the fiber is done. Its state needs no locks: one task at a
/// time drives a fiber, and only the cross-fiber state in ``Fiber`` is shared.
final class FiberLoop {
    let fiber: Fiber
    private(set) var context: Context
    var interruptible: Bool
    var stack: [Frame] = []
    /// Whether the loop may give up its thread: false while it runs inside `runSync`.
    var canYield = true
    private var maxOps: Int
    private var opCount = 0
    private var seenInterruptions = 0

    init(fiber: Fiber, context: Context, interruptible: Bool) {
        self.fiber = fiber
        self.context = context
        self.interruptible = interruptible
        maxOps = FiberLoop.maxOps(in: context)
    }

    func setContext(_ context: Context) {
        self.context = context
        maxOps = FiberLoop.maxOps(in: context)
    }

    /// The task executor the fiber's tasks prefer, from the context's scheduler.
    var executor: (any TaskExecutor)? {
        (context[References.scheduler] as? Scheduler)?.executor
    }

    private static func maxOps(in context: Context) -> Int {
        max(1, context[References.maxOpsBeforeYield] as? Int ?? 2048)
    }

    /// Runs from `start` until the fiber finishes, suspends or must yield.
    ///
    /// With `deliversFirst`, `start` is the resumption of a claimed wait, which takes its first
    /// step before the loop notices an interruption, as it would at registration.
    func run(_ start: Instruction, deliversFirst: Bool = false) -> Outcome {
        var instruction = start
        var defersInterruption = deliversFirst
        while true {
            let interruptions = fiber.interruptionCount
            if interruptions != seenInterruptions, !defersInterruption,
                noticesInterruption(before: instruction)
            {
                seenInterruptions = interruptions
                if interruptible { instruction = .fail(fiber.interruptedCause) }
            }
            defersInterruption = false
            switch instruction {
            case .evaluate(let effect):
                switch evaluate(effect) {
                case .next(let next): instruction = next
                case .suspend(let suspension): return .suspended(suspension)
                case .yield: return .yielded(.succeed(.void))
                }
                // Counting after the step guarantees progress between yields, even with a
                // budget of one.
                opCount += 1
                if canYield, opCount >= maxOps {
                    opCount = 0
                    return .yielded(instruction)
                }
            case .succeed(let value):
                if let frame = stack.popLast() {
                    instruction = resume(frame, with: value)
                } else if let next = superviseChildren(.success(value)) {
                    instruction = next
                } else {
                    return .done(.success(value))
                }
            case .fail(let cause):
                switch unwind(cause) {
                case .next(let next):
                    instruction = next
                case .exhausted(let cause):
                    guard let next = superviseChildren(.failure(cause)) else {
                        return .done(.failure(cause))
                    }
                    instruction = next
                }
            }
        }
    }

    /// Whether a new interruption takes effect before `instruction`.
    ///
    /// A value reaches the frame that receives it first, as in Effect, where a primitive hands
    /// its result to its continuation in one step that no other fiber can interrupt; otherwise
    /// an interruption could drop a value already claimed, such as a queue item. Only the
    /// fiber's own interruption during that step replaces the value, as Effect's deferred
    /// interrupt does.
    private func noticesInterruption(before instruction: Instruction) -> Bool {
        let interruptedItself = fiber.takeSelfInterruption()
        guard case .succeed = instruction else { return true }
        return interruptedItself
    }

    /// Before a fiber with live children publishes its exit, it becomes uninterruptible,
    /// interrupts them and waits for them, as Effect's `interruptChildren` does.
    private func superviseChildren(_ exit: Exit) -> Instruction? {
        let children = fiber.liveChildren
        guard !children.isEmpty else { return nil }
        interruptible = false
        let interruptAll = Fiber.interruptAll(children, as: fiber.id)
        return .evaluate(interruptAll.flatMap { _ in Effect(exit: exit) })
    }

    /// Runs `body`, turning an error it throws into a defect.
    func attempt(_ body: () throws -> Instruction) -> Instruction {
        do {
            return try body()
        } catch {
            return .fail(.defect(error))
        }
    }

    /// Enters an uninterruptible region that the next popped frame leaves again.
    func enterUninterruptible() {
        guard interruptible else { return }
        interruptible = false
        stack.append(.setInterruptible(true))
    }
}
