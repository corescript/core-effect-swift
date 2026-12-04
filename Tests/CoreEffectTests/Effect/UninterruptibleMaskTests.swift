import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `Effect.test.ts`, `describe("interruption")` /
/// `describe("uninterruptibleMask")`, plus the nested-mask and `interruptible` restoration rules.
@Suite("Effect interruption: uninterruptibleMask")
struct UninterruptibleMaskTests {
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
}
