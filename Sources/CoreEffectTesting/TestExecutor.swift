public import CoreEffect
import Dispatch
import Foundation
import Synchronization

/// A deterministic, single-threaded executor for tests that knows when the fibers running under
/// it have settled.
///
/// Every job of the tasks that prefer it, the tasks of fibers and of their `async` operations,
/// runs on one dedicated thread, strictly in the order it was enqueued. The executor is
/// *quiescent* when no job is queued or running: every fiber has then finished or is suspended
/// on something outside the executor, such as a ``TestClock`` sleep, a `Deferred` or an external
/// Swift task. ``drainUntilQuiescent()`` waits for that moment, which is how ``TestClock`` lets
/// fibers run between virtual-time ticks.
///
/// The thread stops once the executor is released.
public final class TestExecutor: SerialExecutor, TaskExecutor, Sendable {
    /// How many jobs a drain runs before it gives up on fibers that never settle.
    public let maxJobsPerDrain: Int
    private let state = Mutex(State())
    private let available = DispatchSemaphore(value: 0)

    private struct State {
        var jobs = JobQueue()
        var isRunningJob = false
        var drains: [Drain] = []
        var jobsSinceIdle = 0
    }

    /// A fiber waiting for quiescence, resumed with `.void`, or with a defect when the executor
    /// never settles.
    private struct Drain {
        let resume: @Sendable (Effect) -> Void
    }

    /// Creates an executor and starts its thread.
    ///
    /// A drain that runs more than `maxJobsPerDrain` jobs without the executor settling ends
    /// with a ``NonQuiescentDefect`` instead of waiting forever for fibers that never suspend.
    public init(maxJobsPerDrain: Int = 100_000) {
        self.maxJobsPerDrain = maxJobsPerDrain
        let thread = Thread { [weak self, available] in
            while true {
                available.wait()
                guard let self else { return }
                self.step()
            }
        }
        thread.name = "CoreEffectTesting.TestExecutor"
        thread.start()
    }

    deinit {
        available.signal()
    }

    /// Adds `job` to the back of the queue.
    public func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        state.withLock { $0.jobs.append(job) }
        available.signal()
    }

    /// An effect that suspends the calling fiber until the executor is quiescent: until every
    /// other fiber running under it has finished or suspended on an external waiter.
    ///
    /// It dies with a ``NonQuiescentDefect`` when fibers keep running for ``maxJobsPerDrain``
    /// jobs without settling, such as a fiber that loops forever without waiting on anything.
    public func drainUntilQuiescent() -> Effect {
        .callback { resume in
            self.state.withLock { $0.drains.append(Drain(resume: resume)) }
            self.available.signal()
            return nil
        }
    }

    /// Whether no job is queued or running.
    public var isQuiescent: Bool {
        state.withLock { $0.jobs.isEmpty && !$0.isRunningJob }
    }

    /// Runs the next job, or, when there is none, releases the drains waiting for quiescence.
    private func step() {
        let (job, settled, gaveUp) = state.withLock { state -> (UnownedJob?, [Drain], [Drain]) in
            guard let job = state.jobs.removeFirst() else {
                defer { state.drains = [] }
                state.jobsSinceIdle = 0
                return (nil, state.drains, [])
            }
            state.isRunningJob = true
            guard !state.drains.isEmpty else { return (job, [], []) }
            state.jobsSinceIdle += 1
            guard state.jobsSinceIdle > maxJobsPerDrain else { return (job, [], []) }
            defer { state.drains = [] }
            state.jobsSinceIdle = 0
            return (job, [], state.drains)
        }
        for drain in settled { drain.resume(.void) }
        let defect = NonQuiescentDefect(jobs: maxJobsPerDrain)
        for drain in gaveUp { drain.resume(.die(defect)) }
        if let job { run(job) }
    }

    private func run(_ job: UnownedJob) {
        job.runSynchronously(
            isolatedTo: asUnownedSerialExecutor(),
            taskExecutor: asUnownedTaskExecutor()
        )
        let settled = state.withLock { state in
            state.isRunningJob = false
            return state.jobs.isEmpty && !state.drains.isEmpty
        }
        if settled { available.signal() }
    }
}

/// The defect of a drain whose fibers kept running without settling.
public struct NonQuiescentDefect: Error, Sendable, Equatable, CustomStringConvertible {
    /// How many jobs ran while the drain waited.
    public let jobs: Int

    /// Describes a drain that gave up after `jobs` jobs.
    public init(jobs: Int) {
        self.jobs = jobs
    }

    /// A sentence explaining why the test runtime gave up.
    public var description: String {
        "The test runtime never became quiescent: fibers ran \(jobs) jobs without all of them "
            + "finishing or suspending. A fiber loops forever without waiting on anything, so "
            + "the test clock cannot advance past it."
    }
}

/// A first-in, first-out queue of jobs with amortized constant-time removal from the front.
private struct JobQueue {
    private var storage: [UnownedJob] = []
    private var head = 0

    var isEmpty: Bool { head == storage.count }

    mutating func append(_ job: UnownedJob) {
        storage.append(job)
    }

    mutating func removeFirst() -> UnownedJob? {
        guard head < storage.count else { return nil }
        let job = storage[head]
        head += 1
        if head == storage.count {
            storage.removeAll(keepingCapacity: true)
            head = 0
        } else if head >= 1024, head * 2 >= storage.count {
            storage.removeFirst(head)
            head = 0
        }
        return job
    }
}
