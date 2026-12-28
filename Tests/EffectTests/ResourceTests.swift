import Effect
import Testing

/// Typed finalization, resources, scopes and interruption (CS-0001 §3 "Resources &
/// Finalization", "Interruption Control", §5), ported from Effect 4.1.7 `Effect.test.ts`
/// (`describe("finalization")`, `describe("acquireRelease")`, `describe("forkIn")`,
/// `describe("forkScoped")`, `describe("uninterruptibleMask")`) and `Scope.test.ts`.
@Suite("Resources, scopes and interruption")
struct ResourceTests {
    @Test("acquireUseRelease usage result")
    func acquireUseRelease() async throws {
        let log = Log()
        let program = Effect.acquireUseRelease(
            acquire: log.record("acquire").as(1).widenFailure(to: TestError.self),
            release: { resource, exit in log.record("release \(resource) \(exit.isSuccess)") },
            use: { resource in Effect<Int, TestError, NoRequirements>.succeed(resource + 41) }
        )
        #expect(try await Effect.run(program) == 42)
        #expect(log.entries == ["acquire", "release 1 true"])
    }

    @Test("error in just usage")
    func acquireUseReleaseFailure() async {
        let log = Log()
        let program = Effect.acquireUseRelease(
            acquire: Effect<Int, TestError, NoRequirements>.succeed(1),
            release: { _, exit in log.record("release \(exit.cause?.firstError?.message ?? "")") },
            use: { _ in Effect<Int, TestError, NoRequirements>.fail(TestError("use")) }
        )
        #expect(await runExit(program).cause?.firstError == TestError("use"))
        #expect(log.entries == ["release use"])
    }

    @Test("fail ensuring, onExit, onError and onInterrupt run in order")
    func finalizers() async {
        let log = Log()
        let failed = Effect<Int, TestError, NoRequirements>.fail(TestError("e"))
            .onError { cause in log.record("error \(cause.failures.count)") }
            .onInterrupt { _ in log.record("not interrupted") }
            .onExit { exit in log.record("exit \(exit.isFailure)") }
            .ensuring(log.record("ensuring"))
        #expect(await runExit(failed).cause?.firstError == TestError("e"))
        #expect(log.entries == ["error 1", "exit true", "ensuring"])
    }

    @Test("onExit - callback observes interrupt exit when the fiber is interrupted")
    func onExitSeesInterruption() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let fiber = Effect.fork(
            started.succeed(()).andThen(Effect<Int, Never, NoRequirements>.never)
                .onExit { exit in log.record("interrupted \(exit.hasInterrupts)") }
                .onInterrupt { fibers in log.record("by \(fibers.count)") }
        )
        try await Effect.run(started.awaitValue)
        _ = try await Effect.run(fiber.interrupt(as: 5))
        #expect(log.entries == ["interrupted true", "by 1"])
    }

    @Test("releases on interrupt")
    func acquireReleaseOnInterrupt() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let resource = Effect.acquireRelease(acquire: log.record("acquire")) { _, exit in
            log.record("release \(exit.hasInterrupts)")
        }
        let scoped = Effect.scoped(
            resource.andThen(started.succeed(())).andThen(Effect<Void, Never, NoRequirements>.never)
        )
        let fiber = Effect.fork(scoped)
        try await Effect.run(started.awaitValue)
        _ = try await Effect.run(fiber.interrupt)
        #expect(log.entries == ["acquire", "release true"])
    }

    @Test("scoped runs finalizers in reverse order with the scope's exit")
    func scopedFinalizers() async throws {
        let log = Log()
        let program = Effect.scoped(
            Effect.addFinalizer(log.record("first"))
                .andThen(Effect.addFinalizerExit { exit in log.record("second \(exit.isSuccess)") })
                .andThen(ScopedEffect.scope.map { scope in scope.strategy })
        )
        #expect(try await Effect.run(program) == .sequential)
        #expect(log.entries == ["second true", "first"])
    }

    @Test("forkIn is interrupted when scope is closed")
    func forkInScope() async throws {
        let log = Log()
        let scope = CloseableScope()
        let started = Deferred<Void, Never>()
        let fiber = try await Effect.run(
            started.succeed(()).andThen(Effect<Int, Never, NoRequirements>.never)
                .onInterrupt { _ in log.record("interrupted") }
                .fork(in: scope)
        )
        try await Effect.run(started.awaitValue)
        try await Effect.run(scope.close(.succeed(())))
        #expect(try await Effect.run(fiber.awaitExit).hasInterrupts)
        #expect(log.entries == ["interrupted"])
        #expect(scope.isClosed)
    }

    @Test("forkScoped is interrupted when scope is closed")
    func forkScoped() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let program = Effect.scoped(
            started.succeed(()).andThen(Effect<Int, Never, NoRequirements>.never)
                .onInterrupt { _ in log.record("interrupted") }
                .forkScoped()
                .andThen(started.awaitValue)
        )
        _ = try await Effect.run(program)
        #expect(log.entries == ["interrupted"])
    }

    @Test("a forked scope closes with its parent, and finalizers added late run at once")
    func closeableScope() async throws {
        let log = Log()
        let parent = CloseableScope(strategy: .parallel)
        let child = try await Effect.run(parent.fork())
        try await Effect.run(child.addFinalizer(log.record("child")))
        try await Effect.run(parent.close(.succeed(())))
        #expect(child.isClosed && child.strategy == .parallel)
        try await Effect.run(parent.addFinalizer(log.record("late")))
        #expect(log.entries == ["child", "late"])
    }

    @Test("uninterruptibleMask defers a pending interrupt until the masked region completes")
    func uninterruptibleMask() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let release = Deferred<Void, Never>()
        let masked = Effect<Void, Never, NoRequirements>.uninterruptibleMask { restore in
            started.succeed(()).andThen(release.awaitValue)
                .andThen(log.record("masked region finished"))
                .andThen(restore(log.record("restored")))
        }
        let fiber = Effect.fork(masked)
        try await Effect.run(started.awaitValue)
        let interruption = Effect.fork(fiber.interrupt)
        _ = try await Effect.run(release.succeed(()))
        #expect(try await Effect.run(interruption.join).hasInterrupts)
        #expect(log.entries == ["masked region finished"])
    }

    @Test("uninterruptible and interruptible regions")
    func interruptibility() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let release = Deferred<Void, Never>()
        let region = started.succeed(()).andThen(release.awaitValue)
            .andThen(log.record("finished"))
            .uninterruptible
        let fiber = Effect.fork(region)
        try await Effect.run(started.awaitValue)
        let interruption = Effect.fork(fiber.interrupt)
        _ = try await Effect.run(release.succeed(()))
        _ = try await Effect.run(interruption.join)
        #expect(log.entries == ["finished"])
        let interruptible = Effect<Int, Never, NoRequirements>.never.interruptible.uninterruptible
        #expect(await runExit(Effect.raceFirst(interruptible, Effect.succeed(1))).isSuccess)
        let disconnected = Effect<Int, Never, NoRequirements>.never.disconnect
        #expect(await runExit(Effect.raceFirst(disconnected, Effect.succeed(2))).isSuccess)
    }

    @Test("a scoped effect forked detached or in a scope adds its finalizers to the current scope")
    func scopedForks() async throws {
        let log = Log()
        let resource = Effect.acquireRelease(
            acquire: log.record("acquire"),
            release: { _, _ in log.record("release") }
        )
        let detached = Effect.scoped(
            resource.forkDetached()
                .flatMap { fiber in fiber.join }
                .andThen(log.record("joined"))
        )
        try await Effect.run(detached)
        #expect(log.entries == ["acquire", "joined", "release"])

        let scope = CloseableScope()
        let started = Deferred<Void, Never>()
        let program = Effect.scoped(
            resource.andThen(started.succeed(())).andThen(Effect<Int, Never, NoRequirements>.never)
                .fork(in: scope)
                .flatMap { fiber in
                    started.awaitValue.andThen(scope.close(.succeed(()))).andThen(fiber.awaitExit)
                }
                .map(\.hasInterrupts)
        )
        #expect(try await Effect.run(program))
        #expect(log.entries.suffix(2) == ["acquire", "release"])
        try await Effect.run(Effect.scoped(resource.disconnect.andThen(log.record("disconnected"))))
        #expect(log.entries.suffix(3) == ["acquire", "disconnected", "release"])
    }
}
