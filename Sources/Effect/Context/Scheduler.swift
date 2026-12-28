import CoreEffect

/// Where fibers run their work: the Swift task executor they prefer, as Effect's `Scheduler`.
///
/// The fiber's scheduler is the value of ``References/Scheduler``. By default it names no
/// executor, so fibers run on the global cooperative pool; a test runtime installs its
/// single-threaded test executor.
public struct Scheduler: Sendable {
    /// The preferred task executor, or `nil` for the global cooperative pool.
    public let executor: (any TaskExecutor)?

    /// Creates a scheduler preferring `executor`, or the global pool when it is `nil`.
    public init(executor: (any TaskExecutor)?) {
        self.executor = executor
    }

    var raw: CoreEffect.Scheduler {
        CoreEffect.Scheduler(executor: executor)
    }
}
