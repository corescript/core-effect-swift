import Effect
import Testing

/// Typed `Latch`, ported from Effect 4.1.7 `packages/effect/test/Latch.test.ts`: the erased tests
/// cover waking and interruption; these cover what the types add, the gated effect's value,
/// typed failure and requirements passing through.
@Suite("Latch (typed)")
struct LatchTests {
    @Test("release wakes current waiters and keeps the latch closed")
    func release() async throws {
        let latch = try await Effect.run(Latch.make())
        let waiter = try await forkImmediately(latch.wait)
        #expect(waiter.poll() == nil)
        #expect(try await Effect.run(latch.release))
        #expect(try await Effect.run(waiter.join) == ())
        #expect(latch.isOpen == false)
    }

    @Test("isOpen reflects the state of the latch")
    func isOpen() async throws {
        let latch = Latch(isOpen: false)
        #expect(latch.isOpen == false)
        #expect(try await Effect.run(latch.open))
        #expect(latch.isOpen)
        #expect(try await Effect.run(latch.release) == false)
        #expect(latch.closeSync())
        #expect(latch.openSync())
        #expect(try await Effect.run(latch.close))
    }

    @Test("open then close does not resume waiters registered after close")
    func openThenClose() async throws {
        let latch = Latch()
        let before = try await forkImmediately(latch.wait)
        _ = try await Effect.run(latch.open.andThen(latch.close))
        let after = try await forkImmediately(latch.wait)
        #expect(try await Effect.run(before.join) == ())
        #expect(after.poll() == nil)
        _ = try await Effect.run(after.interrupt)
    }

    @Test("whenOpen runs the effect once the latch opens, keeping its types")
    func whenOpen() async throws {
        let latch = Latch()
        let failing: Effect<Int, TestError, NoRequirements> = latch.whenOpen(
            Effect<Int, TestError, NoRequirements>.fail(TestError("boom"))
        )
        let stepped: Effect<Int, Never, any ProvidesStep> = latch.whenOpen(Effect.step)
        let waiter = try await forkImmediately(stepped.providingService(StepService.self, 4))
        #expect(waiter.poll() == nil)
        #expect(latch.openSync())
        #expect(try await Effect.run(waiter.join) == 4)
        #expect(await runExit(failing).cause?.firstError == TestError("boom"))
    }
}
