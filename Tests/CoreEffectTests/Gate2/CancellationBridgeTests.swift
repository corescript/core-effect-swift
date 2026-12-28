import CoreEffect
import Testing

/// CS-0001 verification gate 2 and "Interruption Model vs. Swift Task.cancel()": cancelling the
/// Swift task awaiting `runExit` interrupts the fiber as task cancellation, and waits for its
/// uninterruptible async finalizers, which never see the cancellation.
@Suite("Swift task cancellation bridge")
struct CancellationBridgeTests {
    /// A body that signals `started` and waits forever, with a finalizer that sleeps on Swift's
    /// clock and records how its sleep ended.
    private static func program(started: Deferred, log: Log) -> Effect {
        started.succeed(()).andThen(.never).ensuring(
            Effect.sync { log.append("finalizer task cancelled: \(Task.isCancelled)") }
                .andThen(
                    .async {
                        do {
                            try await Task.sleep(for: .milliseconds(50))
                            return "slept"
                        } catch {
                            return "sleep threw \(error)"
                        }
                    }
                )
                .flatMap { log.record("\($0)") }
        )
    }

    @Test(
        "cancelling runExit waits for an uninterruptible async finalizer that does not see CancellationError"
    )
    func runExitWaitsForFinalizer() async throws {
        let started = Deferred()
        let log = Log()
        let task = Task { await Effect.runExit(Self.program(started: started, log: log)) }
        _ = try await run(started.awaitValue)
        task.cancel()
        let exit = await task.value
        #expect(log.entries == ["finalizer task cancelled: false", "slept"])
        #expect(exit.cause?.hasInterruptsOnly == true)
        #expect(exit.cause?.interruptors.isEmpty == true)
        guard case .interruption(nil)? = exit.cause?.reasons.first else {
            Issue.record("expected an interruption by task cancellation, fiber ID nil")
            return
        }
    }

    @Test("cancelling run throws CancellationError only after the finalizers ran")
    func runThrowsAfterFinalizers() async throws {
        let started = Deferred()
        let log = Log()
        let task = Task { _ = try await Effect.run(Self.program(started: started, log: log)) }
        _ = try await run(started.awaitValue)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(log.entries == ["finalizer task cancelled: false", "slept"])
    }

    @Test("an uninterruptible region started before cancellation runs to completion")
    func uninterruptibleRegionCompletes() async throws {
        let started = Deferred()
        let log = Log()
        let region = started.succeed(())
            .andThen(.async { try await Task.sleep(for: .milliseconds(20)) })
            .andThen(log.record("region end"))
            .uninterruptible
            .andThen(log.record("after region"))
        let task = Task { await Effect.runExit(region) }
        _ = try await run(started.awaitValue)
        task.cancel()
        let exit = await task.value
        #expect(log.entries == ["region end"])
        #expect(exit.cause?.hasInterruptsOnly == true)
    }

    @Test("a task cancelled before the run starts interrupts the fiber at once")
    func alreadyCancelled() async {
        let log = Log()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await Effect.runExit(log.record("ran").andThen(.never))
        }
        let exit = await task.value
        #expect(exit.cause?.hasInterruptsOnly == true)
    }
}
