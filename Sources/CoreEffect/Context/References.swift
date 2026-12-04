/// The references the runtime itself reads.
public enum References {
    /// How many instructions a fiber runs before it yields its thread with `Task.yield()`; an
    /// `Int`, by default 2048 as in Effect.
    public static let maxOpsBeforeYield = Reference("effect/Scheduler/MaxOpsBeforeYield") { 2048 }

    /// The limit `Concurrency.inherit` resolves to; a ``Concurrency``, by default `.unbounded`.
    public static let currentConcurrency = Reference("effect/References/CurrentConcurrency") {
        Concurrency.unbounded
    }

    /// Where fibers run; a ``Scheduler``, by default Swift's cooperative pool.
    public static let scheduler = Reference("effect/Scheduler") { Scheduler(executor: nil) }
}

/// Where fibers run: the task executor a fiber's Swift task prefers.
///
/// A fiber's task, the tasks of the fibers it forks and the tasks `Effect.async` starts all
/// prefer this executor. With no executor they run on Swift's global cooperative pool.
public struct Scheduler: Sendable {
    /// The preferred task executor, or `nil` for the global cooperative pool.
    public let executor: (any TaskExecutor)?

    /// Creates a scheduler preferring `executor`, or the global pool when it is `nil`.
    public init(executor: (any TaskExecutor)?) {
        self.executor = executor
    }
}
