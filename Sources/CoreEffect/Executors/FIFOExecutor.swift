import Dispatch
import Foundation
import Synchronization

/// An executor that runs every job on one dedicated thread, strictly in the order the jobs were
/// enqueued.
///
/// It reproduces JavaScript's single-threaded job queue: as a task executor preference it makes
/// fibers take turns in FIFO order, and as an actor's serial executor (see ``Worker``) it confines
/// the actor to its thread. The thread stops once the executor is released.
public final class FIFOExecutor: SerialExecutor, TaskExecutor, Sendable {
    /// The executor's label, which also names its thread where the platform reports thread names.
    public let label: String
    private let jobs = Mutex(JobQueue())
    private let available = DispatchSemaphore(value: 0)

    /// Creates an executor labelled `label` and starts its thread.
    public init(label: String) {
        self.label = label
        let thread = Thread { [weak self, available] in
            while true {
                available.wait()
                guard let self else { return }
                self.runNextJob()
            }
        }
        thread.name = label
        thread.start()
    }

    deinit {
        available.signal()
    }

    /// Adds `job` to the back of the queue.
    public func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        jobs.withLock { $0.append(job) }
        available.signal()
    }

    private func runNextJob() {
        guard let job = jobs.withLock({ $0.removeFirst() }) else { return }
        job.runSynchronously(
            isolatedTo: asUnownedSerialExecutor(),
            taskExecutor: asUnownedTaskExecutor()
        )
    }
}

/// A first-in, first-out queue of jobs with amortized constant-time removal from the front.
private struct JobQueue {
    private var storage: [UnownedJob] = []
    private var head = 0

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
