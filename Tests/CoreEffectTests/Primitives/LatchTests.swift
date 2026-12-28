import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Latch.test.ts`.
///
/// Upstream batches wake-ups through a scheduler's dispatcher; here a release resumes the waiters
/// at once, so the ports wait for the woken fibers instead of yielding.
@Suite("Latch")
struct LatchTests {
    @Test("release wakes current waiters and keeps the latch closed")
    func releaseWakesWaiters() async throws {
        let latch = Latch()
        let waiter = try await forkImmediately(latch.wait)
        #expect(waiter.poll() == nil)
        #expect(try await value(latch.release, as: Bool.self))
        #expect(await waiter.awaitExit().isSuccess)
        #expect(!latch.isOpen)
    }

    @Test("isOpen reflects the state of the latch")
    func isOpen() async throws {
        let latch = Latch()
        #expect(!latch.isOpen)
        #expect(try await value(latch.open, as: Bool.self))
        #expect(latch.isOpen)
        #expect(try await !value(latch.open, as: Bool.self))
    }

    @Test("open then close does not resume waiters registered after close")
    func closeAfterOpen() async throws {
        let latch = Latch()
        let before = try await forkImmediately(latch.wait)
        #expect(latch.openSync())
        #expect(latch.closeSync())
        let after = try await forkImmediately(latch.wait)
        #expect(await before.awaitExit().isSuccess)
        #expect(after.poll() == nil)
        _ = try await run(after.interrupt)
    }

    @Test("release does not resume waiters registered after the release")
    func releaseCoversOnlyCurrentWaiters() async throws {
        let latch = Latch()
        let covered = try await forkImmediately(latch.wait)
        _ = try await run(latch.release)
        let late = try await forkImmediately(latch.wait)
        #expect(await covered.awaitExit().isSuccess)
        #expect(late.poll() == nil)
        _ = try await run(late.interrupt)
    }

    @Test("release succeeds with false on an open latch")
    func releaseOnOpenLatch() async throws {
        let latch = Latch(isOpen: true)
        #expect(try await !value(latch.release, as: Bool.self))
        _ = try await run(latch.wait)
    }

    @Test("await is interruptible and cleans up interrupted waiters")
    func interruptedWaiterIsRemoved() async throws {
        let latch = Latch()
        let log = Log()
        let interrupted = try await forkImmediately(latch.wait.andThen(log.record("interrupted")))
        _ = try await run(interrupted.interrupt)
        #expect(await interrupted.wasInterrupted)
        let live = try await forkImmediately(latch.wait.andThen(log.record("live")))
        #expect(live.poll() == nil)
        _ = try await run(latch.release)
        _ = try await run(live.join)
        #expect(log.entries == ["live"])
        #expect(!latch.isOpen)
    }

    @Test("whenOpen runs the effect once the latch opens")
    func whenOpen() async throws {
        let latch = Latch()
        let fiber = try await forkImmediately(latch.whenOpen(.succeed(1)))
        #expect(fiber.poll() == nil)
        _ = try await run(latch.open)
        #expect(try await value(fiber.join, as: Int.self) == 1)
        #expect(try await value(latch.whenOpen(.succeed(2)), as: Int.self) == 2)
    }
}
