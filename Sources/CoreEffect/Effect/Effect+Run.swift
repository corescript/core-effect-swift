extension Effect {
    /// Starts `effect` on a new root fiber and returns the fiber at once.
    ///
    /// The fiber runs with `context`, and its task, the tasks of the fibers it forks and the
    /// tasks of its `async` operations prefer `executor`; with no executor, the context's
    /// ``References/scheduler`` decides, by default Swift's global cooperative pool.
    public static func runFork(
        _ effect: Effect,
        executor: (any TaskExecutor)? = nil,
        context: Context = Context()
    ) -> Fiber {
        let fiber = Fiber(parent: nil)
        FiberLoop.launch(
            effect,
            on: fiber,
            context: rootContext(context, executor),
            interruptible: true
        )
        return fiber
    }

    /// Runs `effect` on a new root fiber and returns its exit once the fiber has finished.
    ///
    /// Cancelling the calling Swift task interrupts the fiber, as Swift task cancellation
    /// (fiber ID `nil`), and still waits for it: uninterruptible regions complete and finalizers
    /// run, on the fiber's own task, which is never cancelled, before this returns.
    public static func runExit(
        _ effect: Effect,
        executor: (any TaskExecutor)? = nil,
        context: Context = Context()
    ) async -> Exit {
        let fiber = runFork(effect, executor: executor, context: context)
        return await withTaskCancellationHandler {
            await fiber.awaitExit()
        } onCancel: {
            fiber.interruptSync(as: nil)
        }
    }

    /// Runs `effect` as ``runExit(_:executor:context:)`` does and returns its value, or throws
    /// its failure as ``Exit/value()`` does.
    public static func run(
        _ effect: Effect,
        executor: (any TaskExecutor)? = nil,
        context: Context = Context()
    ) async throws -> Any {
        try await runExit(effect, executor: executor, context: context).value()
    }

    /// Runs `effect` synchronously on the calling thread and returns its exit.
    ///
    /// An effect that reaches an asynchronous boundary, such as a callback that does not resume
    /// at once or a join on another fiber, cannot finish synchronously: the fiber is interrupted
    /// and left to run its finalizers on a task of its own, and the exit is a defect,
    /// ``AsyncFiberDefect``.
    public static func runSyncExit(
        _ effect: Effect,
        executor: (any TaskExecutor)? = nil,
        context: Context = Context()
    ) -> Exit {
        runSyncExit(effect, on: Fiber(parent: nil), executor: executor, context: context)
    }

    /// Runs `effect` synchronously on the root fiber `fiber`, as
    /// ``runSyncExit(_:executor:context:)`` does.
    static func runSyncExit(
        _ effect: Effect,
        on fiber: Fiber,
        executor: (any TaskExecutor)?,
        context: Context
    ) -> Exit {
        let loop = FiberLoop(
            fiber: fiber,
            context: rootContext(context, executor),
            interruptible: true
        )
        loop.canYield = false
        let outcome = Fiber.$current.withValue(fiber) { loop.run(.evaluate(effect)) }
        if case .done(let exit) = outcome {
            fiber.complete(exit)
            return exit
        }
        fiber.interruptSync(as: nil)
        FiberLoop.spawn(loop, .resume(outcome), detached: true)
        return .die(AsyncFiberDefect(fiberID: fiber.id))
    }

    /// Runs `effect` as ``runSyncExit(_:executor:context:)`` does and returns its value, or
    /// throws its failure as ``Exit/value()`` does.
    public static func runSync(
        _ effect: Effect,
        executor: (any TaskExecutor)? = nil,
        context: Context = Context()
    ) throws -> Any {
        try runSyncExit(effect, executor: executor, context: context).value()
    }

    private static func rootContext(_ context: Context, _ executor: (any TaskExecutor)?) -> Context
    {
        guard let executor else { return context }
        return context.adding(References.scheduler, Scheduler(executor: executor))
    }
}

/// The defect raised when an effect run synchronously reaches an asynchronous boundary.
public struct AsyncFiberDefect: Error, Sendable, Equatable, CustomStringConvertible {
    /// The ID of the fiber that could not finish synchronously.
    public let fiberID: Int

    /// Describes the fiber with ID `fiberID` suspending inside a synchronous run.
    public init(fiberID: Int) {
        self.fiberID = fiberID
    }

    /// A sentence naming the fiber.
    public var description: String {
        "Fiber #\(fiberID) suspended at an asynchronous boundary inside a synchronous run."
    }
}
