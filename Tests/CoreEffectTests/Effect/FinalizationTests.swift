import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `Effect.test.ts`, `describe("finalization")`, plus the ordering of
/// `ensuring`, `onExit`, `onInterrupt` and `onError` that CS-0001's verification lists.
@Suite("Effect finalization")
struct FinalizationTests {
    private static let throwing: @Sendable (Exit) throws -> Effect = { _ in
        throw TestError("finalizer defect")
    }

    @Test("onExit preserves the original failure when the finalizer throws")
    func throwingFinalizerOnFailure() async {
        let exit = await runExit(Effect.fail("body failure").onExit(Self.throwing))
        #expect(exit.shape == #"Failure(Die("body failure"), Die(TestError(finalizer defect)))"#)
    }

    @Test(
        "onExit keeps the original exit unless its finalizer fails, whether the finalizer suspends or returns an exit"
    )
    func finalizerOutcomes() async {
        let suspending: [(Effect, Effect)] = [
            (
                Effect.yieldNow.andThen(.succeed("ignored")),
                Effect.yieldNow.andThen(.fail("finalizer"))
            ),
            (Effect.succeed("ignored"), Effect.fail("finalizer")),
        ]
        for (passing, failing) in suspending {
            #expect(await runExit(Effect.succeed(1).ensuring(passing)).shape == "Success(1)")
            #expect(
                await runExit(Effect.fail("body").ensuring(passing)).shape
                    == #"Failure(Fail("body"))"#
            )
            #expect(
                await runExit(Effect.succeed(1).ensuring(failing)).shape
                    == #"Failure(Fail("finalizer"))"#
            )
            #expect(
                await runExit(Effect.fail("body").ensuring(failing)).shape
                    == #"Failure(Fail("body"), Fail("finalizer"))"#
            )
        }
    }

    @Test("onExit reports a thrown finalizer on success")
    func throwingFinalizerOnSuccess() async {
        let exit = await runExit(Effect.succeed(1).onExit(Self.throwing))
        #expect(exit.shape == "Failure(Die(TestError(finalizer defect)))")
    }

    @Test("an outer onInterrupt still sees the interruption after an inner finalizer throws")
    func outerOnInterruptAfterThrowingFinalizer() async throws {
        let log = Log()
        let exit = try await value(
            Effect.interrupt.onExit(Self.throwing).onInterrupt { _ in log.record("finalized") }
                .exit,
            as: Exit.self
        )
        #expect(log.entries == ["finalized"])
        #expect(exit.shape == "Failure(Interrupt, Die(TestError(finalizer defect)))")
    }

    @Test("nested throwing finalizers do not overflow the stack")
    func nestedThrowingFinalizers() {
        var program = Effect.succeed(1)
        for _ in 0..<20_000 {
            program = program.exit.onExit(Self.throwing)
        }
        #expect(Effect.runSyncExit(program).shape == "Failure(Die(TestError(finalizer defect)))")
    }

    @Test("fail ensuring")
    func failEnsuring() async {
        let log = Log()
        let exit = await runExit(Effect.fail("error").ensuring(log.record("finalized")))
        #expect(exit.shape == #"Failure(Fail("error"))"#)
        #expect(log.entries == ["finalized"])
    }

    @Test("fail on error")
    func failOnError() async {
        let log = Log()
        let exit = await runExit(Effect.fail("error").onError { _ in log.record("finalized") })
        #expect(exit.shape == #"Failure(Fail("error"))"#)
        #expect(log.entries == ["finalized"])
    }

    @Test("finalizer errors merged")
    func finalizerErrorsMerged() async {
        let exit = await runExit(
            Effect.fail("error").ensuring(.die("e2")).ensuring(.die("e3"))
        )
        #expect(exit.shape == #"Failure(Die("error"), Die("e2"), Die("e3"))"#)
    }

    @Test("finalizer errors reported")
    func finalizerErrorsReported() async throws {
        let exit = try await value(
            Effect.succeed(42).ensuring(.die("boom")).forkChild()
                .flatMap(as: Fiber.self) { $0.await },
            as: Exit.self
        )
        #expect(exit.shape == #"Failure(Die("boom"))"#)
    }

    @Test("scoped combines usage and finalizer failures")
    func scopedCombinesFailures() async {
        let exit = await runExit(
            .scoped(
                Effect.addFinalizer { _ in .die("finalizer failure") }.andThen(
                    .fail("usage failure")
                )
            )
        )
        #expect(exit.shape == #"Failure(Die("usage failure"), Die("finalizer failure"))"#)
    }

    @Test("acquireUseRelease usage result")
    func acquireUseReleaseResult() async throws {
        let effect = Effect.acquireUseRelease(
            acquire: .void,
            release: { _, _ in .void },
            use: { _ in .succeed(42) }
        )
        #expect(try await value(effect, as: Int.self) == 42)
    }

    @Test("error in just acquisition")
    func errorInAcquisition() async {
        let log = Log()
        let exit = await runExit(
            .acquireUseRelease(
                acquire: .fail("error"),
                release: { _, _ in log.record("released") },
                use: { _ in log.record("used") }
            )
        )
        #expect(exit.shape == #"Failure(Fail("error"))"#)
        #expect(log.entries.isEmpty)
    }

    @Test("error in just release")
    func errorInRelease() async {
        let exit = await runExit(
            .acquireUseRelease(
                acquire: .void,
                release: { _, _ in .die("error") },
                use: { _ in .void }
            )
        )
        #expect(exit.shape == #"Failure(Die("error"))"#)
    }

    @Test("error in just usage")
    func errorInUsage() async {
        let exit = await runExit(
            .acquireUseRelease(
                acquire: .void,
                release: { _, _ in .void },
                use: { _ in .fail("error") }
            )
        )
        #expect(exit.shape == #"Failure(Fail("error"))"#)
    }

    @Test("combines usage and release failures")
    func combinesUsageAndRelease() async {
        let exit = await runExit(
            .acquireUseRelease(
                acquire: .void,
                release: { _, _ in .fail("release failure") },
                use: { _ in .fail("usage failure") }
            )
        )
        #expect(exit.shape == #"Failure(Fail("usage failure"), Fail("release failure"))"#)
    }

    @Test("acquireUseRelease releases with the use's defect")
    func releaseSeesDefect() async {
        let released = Ref(())
        let exit = await runExit(
            .acquireUseRelease(
                acquire: .succeed("resource"),
                release: { _, exit in released.set(exit) },
                use: { _ in .die("bug") }
            )
        )
        #expect(exit.shape == #"Failure(Die("bug"))"#)
        #expect((released.getSync() as? Exit)?.shape == #"Failure(Die("bug"))"#)
    }

    @Test("onResult - ensures that a cleanup function runs when an effect fails")
    func onExitRunsOnDefect() async {
        let log = Log()
        _ = await runExit(Effect.die("boom").onExit { $0.hasDefects ? log.record("ran") : .void })
        #expect(log.entries == ["ran"])
    }

    @Test("onExit - callback observes interrupt exit when the fiber is interrupted")
    func onExitObservesInterrupt() async throws {
        let log = Log()
        let fiber = try await forkImmediately(
            Effect.never.onExit { log.record($0.hasInterrupts ? "interrupted" : "other") }
        )
        _ = try await run(fiber.interrupt)
        #expect(log.entries == ["interrupted"])
    }

    @Test("ensuring, onExit, onInterrupt and onError run innermost first")
    func finalizerOrdering() async throws {
        let log = Log()
        let fiber = try await forkImmediately(
            Effect.never
                .ensuring(log.record("ensuring"))
                .onError { _ in log.record("onError") }
                .onInterrupt { _ in log.record("onInterrupt") }
                .onExit { _ in log.record("onExit") }
        )
        _ = try await run(fiber.interrupt)
        #expect(log.entries == ["ensuring", "onError", "onInterrupt", "onExit"])
    }

    @Test("onInterrupt and onError skip outcomes they do not handle")
    func selectiveFinalizers() async {
        let log = Log()
        _ = await runExit(Effect.succeed(1).onError { _ in log.record("onError") })
        _ = await runExit(Effect.fail("e").onInterrupt { _ in log.record("onInterrupt") })
        #expect(log.entries.isEmpty)
    }

    @Test("onInterrupt receives the interrupting fiber IDs")
    func onInterruptReceivesInterruptors() async throws {
        let seen = Ref(())
        let fiber = try await forkImmediately(Effect.never.onInterrupt { seen.set($0) })
        fiber.interruptSync(as: 42)
        _ = await fiber.awaitExit()
        #expect(seen.getSync() as? Set<Int> == [42])
    }
}
