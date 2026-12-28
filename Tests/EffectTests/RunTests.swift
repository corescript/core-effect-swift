import Effect
import Testing

/// CS-0001 §8's top-level entry points: `run` throws the typed failure for a pure failure,
/// `CancellationError` for an interruption alone, and `CauseError` otherwise.
@Suite("Effect.run entry points")
struct RunTests {
    @Test("runPromise")
    func run() async throws {
        #expect(try await Effect.run(Effect.succeed(1)) == 1)
        await #expect(throws: TestError("e")) {
            try await Effect.run(Effect<Int, TestError, NoRequirements>.fail(TestError("e")))
        }
        await #expect(throws: CancellationError.self) {
            try await Effect.run(Effect<Int, Never, NoRequirements>.interrupt)
        }
        await #expect(throws: CauseError<Never>.self) {
            try await Effect.run(Effect<Int, Never, NoRequirements>.die(TestError("d")))
        }
    }

    @Test("runExit returns the typed exit")
    func runExit() async {
        let exit = await Effect.runExit(Effect<Int, TestError, NoRequirements>.fail(TestError("e")))
        #expect(exit.cause?.firstError == TestError("e"))
    }

    @Test("runSync runs a synchronous effect and dies at an asynchronous boundary")
    func runSync() throws {
        #expect(try Effect.runSync(Effect.succeed(1).map { $0 + 1 }) == 2)
        let blocked = Effect.runSyncExit(Effect<Int, Never, NoRequirements>.never)
        #expect(blocked.hasDefects)
    }

    @Test("fork starts a root fiber and returns it at once")
    func fork() async throws {
        let fiber = Effect.fork(Effect.succeed(3))
        #expect(try await Effect.run(fiber.join) == 3)
    }

    @Test("cancelling the calling task interrupts the fiber and waits for its finalizers")
    func cancellation() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let effect = started.succeed(()).andThen(Effect<Int, Never, NoRequirements>.never)
            .ensuring(log.record("finalized"))
        let task = Task { try await Effect.run(effect) }
        _ = try await Effect.run(started.awaitValue)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(log.entries == ["finalized"])
    }
}
