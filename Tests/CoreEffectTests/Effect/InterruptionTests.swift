import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `Effect.test.ts`, `describe("interruption")`.
@Suite("Effect interruption")
struct InterruptionTests {
    private let immediately = ForkOptions(startsImmediately: true)

    @Test("skipped handlers drop failures and keep defects when interrupted")
    func skippedHandlersDropFailures() async throws {
        let latch = Deferred()
        let failure = Effect.failCause(.combine(.failure("error"), .defect("defect")))
        let fiber = try await forkImmediately(
            latch.awaitValue.andThen(failure).uninterruptible.catchCause { _ in .void }
        )
        fiber.interruptSync(as: 123)
        latch.open()
        let cause = try #require(await fiber.awaitExit().cause)
        #expect(!cause.hasFailures)
        #expect(cause.hasDefects)
        #expect(cause.interruptors == [123])
    }

    @Test("uninterruptible handlers observe the interruption after skipped handlers")
    func handlersAfterSkippedHandlers() async throws {
        let latch = Deferred()
        let observed = Ref(())
        let effect = latch.awaitValue.andThen(.fail("error")).uninterruptible
            .catch { _ in .void }
            .interruptible
            .exit
            .flatMap { observed.set($0) }
            .uninterruptible
        let fiber = try await forkImmediately(effect)
        fiber.interruptSync(as: 123)
        latch.open()
        _ = await fiber.awaitExit()
        let result = try #require(observed.getSync() as? Exit)
        #expect(result.cause?.hasInterruptsOnly == true)
    }

    @Test("handlers inside an uninterruptible region recover with interruption pending")
    func handlersInsideUninterruptibleRegionRecover() async throws {
        let latch = Deferred()
        let log = Log()
        let fiber = try await forkImmediately(
            latch.awaitValue.andThen(.fail("error"))
                .catch { _ in log.record("recovered") }
                .uninterruptible
        )
        fiber.interruptSync(as: 123)
        latch.open()
        let exit = await fiber.awaitExit()
        #expect(log.entries == ["recovered"])
        #expect(exit.hasInterrupts)
    }

    @Test("a map callback that interrupts its own fiber skips the next map")
    func selfInterruptSkipsNextMap() {
        let log = Log()
        let exit = Effect.runSyncExit(
            Effect.sync { 0 }
                .map { _ in Fiber.current?.interruptSync(as: nil) as Any }
                .map { _ in log.append("ran") }
        )
        #expect(log.entries.isEmpty)
        #expect(exit.hasInterrupts)
    }

    @Test("sync forever is interruptible")
    func syncForeverIsInterruptible() async throws {
        let loop = Effect.suspend { forever(.succeed(1)) }
        let exit = try await value(
            loop.forkChild().flatMap(as: Fiber.self) { $0.interrupt },
            as: Exit.self
        )
        #expect(exit.hasInterrupts)
    }

    @Test("interrupt of never is interrupted with cause")
    func interruptNever() async throws {
        let exit = try await value(
            Effect.never.forkChild().flatMap(as: Fiber.self) { $0.interrupt },
            as: Exit.self
        )
        #expect(exit.cause?.hasInterruptsOnly == true)
    }

    @Test("catch + ensuring + interrupt")
    func catchEnsuringInterrupt() async throws {
        let log = Log()
        let effect = Effect.never.catchCause { _ in log.record("caught") }
            .ensuring(log.record("ensuring"))
            .forkChild(options: immediately)
            .flatMap(as: Fiber.self) { $0.interrupt }
        _ = try await run(effect)
        #expect(log.entries == ["ensuring"])
    }

    @Test("run of interruptible")
    func runOfInterruptible() async throws {
        let log = Log()
        let effect = Effect.never.interruptible.exit
            .flatMap(as: Exit.self) { exit in
                log.record(exit.cause?.hasInterruptsOnly == true ? "recovered" : "other")
            }
            .uninterruptible
            .forkChild(options: immediately)
            .flatMap(as: Fiber.self) { $0.interrupt }
        _ = try await run(effect)
        #expect(log.entries == ["recovered"])
    }

    @Test("alternating interruptibility")
    func alternatingInterruptibility() async throws {
        let log = Log()
        let effect = Effect.never.interruptible.exit.andThen(log.record("1"))
            .uninterruptible.interruptible.exit.andThen(log.record("2"))
            .uninterruptible
            .forkChild(options: immediately)
            .flatMap(as: Fiber.self) { $0.interrupt }
        _ = try await run(effect)
        #expect(log.entries == ["1", "2"])
    }

    @Test("acquireUseRelease use inherits interrupt status")
    func acquireUseReleaseUseInheritsStatus() async throws {
        let started = Deferred()
        let gate = Deferred()
        let log = Log()
        let effect = Effect.acquireUseRelease(
            acquire: .succeed(123),
            release: { _, _ in .void },
            use: { _ in
                started.succeed(()).andThen(gate.awaitValue).andThen(log.record("used"))
            }
        )
        let fiber = Effect.runFork(effect.uninterruptible)
        _ = try await run(started.awaitValue)
        let interrupted = Effect.runFork(fiber.interrupt)
        gate.open()
        _ = await interrupted.awaitExit()
        #expect(log.entries == ["used"])
    }

    @Test("acquireUseRelease release runs when use is interrupted")
    func acquireUseReleaseReleaseRunsOnInterrupt() async throws {
        let released = Ref(())
        let effect = Effect.acquireUseRelease(
            acquire: .sync { 123 },
            release: { resource, exit in
                #expect(resource as? Int == 123)
                return released.set(exit)
            },
            use: { _ in .never }
        )
        let fiber = try await value(effect.forkChild(options: immediately), as: Fiber.self)
        _ = try await run(fiber.interrupt)
        #expect((released.getSync() as? Exit)?.hasInterrupts == true)
        #expect(fiber.poll()?.hasInterrupts == true)
    }

    @Test("callback cannot resume on interrupt")
    func callbackCannotResumeOnInterrupt() async throws {
        let registered = Deferred()
        let resumeLater = Ref(())
        let fiber = Effect.runFork(
            Effect.callback { resume in
                resumeLater.setSync(Box(resume))
                registered.open()
                return nil
            }
        )
        _ = try await run(registered.awaitValue)
        let exit = try await value(fiber.interrupt, as: Exit.self)
        let resume = try #require(resumeLater.getSync() as? Box)
        try resume.unbox(as: (@Sendable (Effect) -> Void).self)(.succeed("foo"))
        #expect(exit.cause?.hasInterruptsOnly == true)
        #expect(fiber.poll()?.cause?.hasInterruptsOnly == true)
    }

    @Test("callback cleanup effect runs on interrupt")
    func callbackCleanupRuns() async throws {
        let log = Log()
        let effect = Effect.callback { _ in log.record("cleaned up") }
            .forkChild(options: immediately)
            .flatMap(as: Fiber.self) { $0.interrupt }
        _ = try await run(effect)
        #expect(log.entries == ["cleaned up"])
    }

    @Test("callback cleanup that suspends and then dies is awaited and added to the interruption")
    func callbackCleanupThatDies() async throws {
        let log = Log()
        let effect = Effect.callback { _ in
            Effect.yieldNow.andThen(log.record("cleanup")).andThen(.die("cleanup defect"))
        }
        .onExit { _ in log.record("outer finalizer") }
        .forkChild(options: immediately)
        .flatMap(as: Fiber.self) { $0.interrupt }
        let exit = try await value(effect, as: Exit.self)
        #expect(log.entries == ["cleanup", "outer finalizer"])
        #expect(exit.hasInterrupts)
        #expect(exit.cause?.defects.contains { $0 as? String == "cleanup defect" } == true)
    }

    @Test("uninterruptibleMask defers a pending interrupt until the masked region completes")
    func maskDefersInterrupt() async throws {
        let masked = Deferred()
        let resume = Deferred()
        let log = Log()
        let child = Effect.runFork(
            .uninterruptibleMask { _ in
                masked.succeed(()).andThen(resume.awaitValue).andThen(
                    log.record("masked region completed")
                )
            }
        )
        _ = try await run(masked.awaitValue)
        child.interruptSync(as: 123)
        #expect(child.poll() == nil)
        resume.open()
        let exit = await child.awaitExit()
        #expect(exit.cause?.interruptors == [123])
        #expect(log.entries == ["masked region completed"])
    }

    @Test(
        "uninterruptibleMask delivers a pending interrupt when restore re-enables interruptibility"
    )
    func restoreDeliversInterrupt() async throws {
        let masked = Deferred()
        let resume = Deferred()
        let log = Log()
        let child = Effect.runFork(
            .uninterruptibleMask { restore in
                masked.succeed(()).andThen(resume.awaitValue).andThen(
                    restore(.suspend { log.record("restored").andThen(.never) })
                )
            }
        )
        _ = try await run(masked.awaitValue)
        child.interruptSync(as: 123)
        resume.open()
        let exit = await child.awaitExit()
        #expect(exit.cause?.interruptors == [123])
        #expect(log.entries.isEmpty)
    }

    @Test("uninterruptibleMask region after a restored section stays uninterruptible")
    func regionAfterRestoreStaysUninterruptible() async throws {
        let afterRestore = Deferred()
        let resume = Deferred()
        let log = Log()
        let child = Effect.runFork(
            .uninterruptibleMask { restore in
                restore(log.record("restored section completed"))
                    .andThen(afterRestore.succeed(()))
                    .andThen(resume.awaitValue)
                    .andThen(log.record("masked region completed"))
            }
        )
        _ = try await run(afterRestore.awaitValue)
        child.interruptSync(as: 123)
        resume.open()
        let exit = await child.awaitExit()
        #expect(exit.cause?.interruptors == [123])
        #expect(log.entries == ["restored section completed", "masked region completed"])
    }

    @Test("nested uninterruptibleMask restore stays uninterruptible")
    func nestedMaskRestore() async throws {
        let started = Deferred()
        let resume = Deferred()
        let log = Log()
        let child = Effect.runFork(
            .uninterruptibleMask { _ in
                .uninterruptibleMask { restore in
                    restore(
                        started.succeed(()).andThen(resume.awaitValue).andThen(
                            log.record("inner end")
                        )
                    )
                }
            }
        )
        _ = try await run(started.awaitValue)
        child.interruptSync(as: 1)
        resume.open()
        let exit = await child.awaitExit()
        #expect(exit.hasInterrupts)
        #expect(log.entries == ["inner end"])
    }

    @Test("interruptible inside an uninterruptible region delivers a pending interrupt at once")
    func interruptibleDeliversPendingInterrupt() async throws {
        let started = Deferred()
        let resume = Deferred()
        let log = Log()
        let child = Effect.runFork(
            started.succeed(()).andThen(resume.awaitValue)
                .andThen(log.record("before").andThen(Effect.never.interruptible))
                .andThen(log.record("after"))
                .uninterruptible
        )
        _ = try await run(started.awaitValue)
        child.interruptSync(as: 7)
        resume.open()
        let exit = await child.awaitExit()
        #expect(exit.cause?.interruptors == [7])
        #expect(log.entries == ["before"])
    }

    @Test("interrupt waits for an uninterruptible async region to finish")
    func interruptWaitsForAsyncRegion() async throws {
        let log = Log()
        let started = Deferred()
        let child = Effect.runFork(
            started.succeed(())
                .andThen(.async { try await Task.sleep(for: .milliseconds(20)) })
                .andThen(log.record("region end"))
                .uninterruptible
                .andThen(log.record("after region"))
        )
        _ = try await run(started.awaitValue)
        let exit = try await value(child.interrupt, as: Exit.self)
        #expect(log.entries == ["region end"])
        #expect(exit.cause?.hasInterruptsOnly == true)
    }
}

/// Repeats `effect` forever.
func forever(_ effect: Effect) -> Effect {
    effect.flatMap { _ in forever(effect) }
}
