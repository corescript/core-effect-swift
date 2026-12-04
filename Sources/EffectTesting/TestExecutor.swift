package import CoreEffectTesting
public import Effect

/// A deterministic, single-threaded executor for tests that knows when the fibers running under
/// it have settled.
///
/// Every job of the tasks that prefer it, the tasks of fibers and of their `async` operations,
/// runs on one dedicated thread, strictly in the order it was enqueued. The executor is
/// *quiescent* when no job is queued or running: every fiber has then finished or is suspended
/// on something outside the executor, such as a ``TestClock`` sleep, a `Deferred` or an external
/// Swift task. ``drainUntilQuiescent()`` waits for that moment, which is how ``TestClock`` lets
/// fibers run between virtual-time ticks. ``runEffectTest(_:)`` runs every effect on a fresh
/// one.
///
/// The thread stops once the executor is released.
public final class TestExecutor: SerialExecutor, TaskExecutor, Sendable {
    package let raw: CoreEffectTesting.TestExecutor

    /// Creates an executor and starts its thread.
    ///
    /// A drain that runs more than `maxJobsPerDrain` jobs without the executor settling ends
    /// with a defect instead of waiting forever for fibers that never suspend.
    public init(maxJobsPerDrain: Int = 100_000) {
        raw = CoreEffectTesting.TestExecutor(maxJobsPerDrain: maxJobsPerDrain)
    }

    /// How many jobs a drain runs before it gives up on fibers that never settle.
    public var maxJobsPerDrain: Int { raw.maxJobsPerDrain }

    /// Whether no job is queued or running.
    public var isQuiescent: Bool { raw.isQuiescent }

    /// Adds `job` to the back of the queue.
    public func enqueue(_ job: consuming ExecutorJob) {
        raw.enqueue(job)
    }

    /// An effect that suspends the calling fiber until the executor is quiescent: until every
    /// other fiber running under it has finished or suspended on an external waiter.
    ///
    /// It dies with a defect when fibers keep running for ``maxJobsPerDrain`` jobs without
    /// settling, such as a fiber that loops forever without waiting on anything.
    public func drainUntilQuiescent() -> Effect<Void, Never, NoRequirements> {
        Effect(core: raw.drainUntilQuiescent())
    }
}
