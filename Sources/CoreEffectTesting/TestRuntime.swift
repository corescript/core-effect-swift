public import CoreEffect

/// A fresh, deterministic runtime for one test: its fibers run on a ``TestExecutor``, time comes
/// from a ``TestClock``, random draws from a seeded ``TestRandom``, and log entries of every level
/// go to a ``TestLogger``.
public struct TestRuntime: Sendable {
    /// The executor every fiber of the runtime runs on.
    public let executor: TestExecutor
    /// The clock effects read and sleep on.
    public let clock: TestClock
    /// The random number generator effects draw from.
    public let random: TestRandom
    /// The logger that captures the entries effects log.
    public let logger: TestLogger

    /// Creates a runtime whose clock reads `initialTime` and whose random generator is seeded
    /// with `seed`.
    public init(initialTime: Instant = .epoch, seed: UInt64 = 0) {
        executor = TestExecutor()
        clock = TestClock(initialTime: initialTime)
        random = TestRandom(seed: seed)
        logger = TestLogger()
    }

    /// The context effects run with: this runtime's scheduler, clock, random generator and
    /// logger, with every log level enabled.
    public var context: Context {
        Context()
            .adding(References.scheduler, Scheduler(executor: executor))
            .adding(References.clock, clock as any Clock)
            .adding(References.random, random as any Random)
            .adding(References.logger, logger as any Logger)
            .adding(References.minimumLogLevel, LogLevel.all)
    }

    /// Runs `effect` on a new root fiber of this runtime and returns its exit once the fiber
    /// has finished.
    ///
    /// Cancelling the calling Swift task interrupts the fiber, as `Effect.runExit` does.
    public func runExit(_ effect: Effect) async -> Exit {
        await Effect.runExit(effect, context: context)
    }

    /// Runs `effect` as ``runExit(_:)`` does and returns its value, or throws its failure as
    /// `Exit.value()` does.
    public func run(_ effect: Effect) async throws -> Any {
        try await runExit(effect).value()
    }
}

/// Runs `effect` on a fresh ``TestRuntime`` and returns its exit.
public func runTestExit(_ effect: Effect) async -> Exit {
    await TestRuntime().runExit(effect)
}

/// Runs `effect` on a fresh ``TestRuntime`` and returns its value, or throws its failure as
/// `Exit.value()` does.
public func runTest(_ effect: Effect) async throws -> Any {
    try await TestRuntime().run(effect)
}
