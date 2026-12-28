import Effect
import Testing

/// Typed fibers (CS-0001 §4), ported from Effect 4.1.7 `Fiber.test.ts` and the fork tests of
/// `Effect.test.ts`.
@Suite("Fiber<Success, Failure>")
struct FiberTests {
    @Test("join succeeds or fails exactly as the fiber did")
    func join() async throws {
        let program = Effect.succeed(1).forkChild().flatMap { fiber in fiber.join }
        #expect(try await Effect.run(program) == 1)
        let failing = Effect<Int, TestError, NoRequirements>.fail(TestError("f")).forkChild()
            .flatMap { fiber in fiber.join }
        #expect(await runExit(failing).cause?.firstError == TestError("f"))
    }

    @Test("awaitExit and poll report the typed exit")
    func awaitExitAndPoll() async throws {
        let fiber = Effect.fork(Effect<Int, TestError, NoRequirements>.fail(TestError("e")))
        let exit = try await Effect.run(fiber.awaitExit)
        #expect(exit.cause?.firstError == TestError("e"))
        #expect(fiber.poll()?.cause?.firstError == TestError("e"))
        #expect(fiber.id > 0)
    }

    @Test("fork is interrupted with parent")
    func childInterruptedWithParent() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let parent = started.succeed(()).andThen(Effect<Void, Never, NoRequirements>.never)
            .onInterrupt { _ in log.record("child interrupted") }
            .forkChild()
            .andThen(started.awaitValue)
        try await Effect.run(parent)
        #expect(log.entries == ["child interrupted"])
    }

    @Test("forkDaemon is not interrupted with parent")
    func detachedOutlivesParent() async throws {
        let release = Deferred<Int, Never>()
        let fiber = try await Effect.run(release.awaitValue.forkDetached())
        #expect(fiber.poll() == nil)
        _ = try await Effect.run(release.succeed(9))
        #expect(try await Effect.run(fiber.join) == 9)
    }

    @Test("interrupt waits for the fiber and returns its exit; interruptFork does not wait")
    func interrupt() async throws {
        let fiber = Effect.fork(Effect<Int, Never, NoRequirements>.never)
        let exit = try await Effect.run(fiber.interrupt(as: 42))
        #expect(exit.cause?.interruptors == [42])
        let other = Effect.fork(Effect<Int, Never, NoRequirements>.never)
        try await Effect.run(other.interruptFork)
        #expect(try await Effect.run(other.awaitExit).cause?.hasInterruptsOnly == true)
    }

    @Test("awaitAll, joinAll and interruptAll over typed fibers")
    func staticHelpers() async throws {
        let fibers = [Effect.fork(Effect.succeed(1)), Effect.fork(Effect.succeed(2))]
        #expect(try await Effect.run(Fiber.joinAll(fibers)) == [1, 2])
        let exits = try await Effect.run(Fiber.awaitAll(fibers))
        #expect(exits.map(\.shape) == ["Success(1)", "Success(2)"])
        let blocked = [
            Effect.fork(Effect<Int, Never, NoRequirements>.never),
            Effect.fork(Effect<Int, Never, NoRequirements>.never),
        ]
        try await Effect.run(Fiber.interruptAll(blocked, as: 7))
        #expect(blocked.allSatisfy { $0.poll()?.cause?.interruptors == [7] })
    }

    @Test("joinAll fails as soon as one fiber fails")
    func joinAllFails() async throws {
        let fibers = [
            Effect.fork(Effect<Int, TestError, NoRequirements>.never),
            Effect.fork(Effect<Int, TestError, NoRequirements>.fail(TestError("first"))),
        ]
        #expect(await runExit(Fiber.joinAll(fibers)).cause?.firstError == TestError("first"))
        try await Effect.run(Fiber.interruptAll(fibers))
    }

    @Test("forked fibers inherit the context")
    func inheritsContext() async throws {
        let program = Effect.reference(References.MaxOpsBeforeYield.self).forkChild()
            .flatMap { fiber in fiber.join }
            .locally(References.MaxOpsBeforeYield.self, 7)
        #expect(try await Effect.run(program) == 7)
    }
}
