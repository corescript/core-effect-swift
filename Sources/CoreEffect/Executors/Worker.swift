/// An isolated thread of execution for CoreScript's workers: an actor on a ``FIFOExecutor`` of
/// its own.
///
/// The actor's methods and every fiber it runs share the worker's thread, taking turns in strict
/// FIFO order as JavaScript jobs do.
public actor Worker {
    private let executor: FIFOExecutor

    /// The executor the actor runs on, which is the worker's own ``FIFOExecutor``.
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        executor.asUnownedSerialExecutor()
    }

    /// The name of the worker's thread.
    public nonisolated var label: String { executor.label }

    /// Creates a worker whose thread is named `label`.
    public init(label: String) {
        executor = FIFOExecutor(label: label)
    }

    /// Runs `effect` on a root fiber on the worker's thread and returns its exit.
    ///
    /// The fiber, the fibers it forks and its `async` operations all prefer the worker's
    /// executor; cancelling the calling task interrupts the fiber as ``Effect/runExit(_:executor:context:)``
    /// does.
    public func run(_ effect: Effect) async -> Exit {
        await Effect.runExit(effect, executor: executor)
    }
}
