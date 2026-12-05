import CoreEffect
import CoreEffectTesting
import Foundation
import Synchronization
import Testing

@Suite("Clock")
struct ClockTests {
    @Test("the live clock reads the system's wall time")
    func liveClockReadsWallTime() async throws {
        let before = Date().timeIntervalSince1970
        let now = try await value(.currentTimeMilliseconds, as: Int.self)
        let after = Date().timeIntervalSince1970
        #expect(Double(now) >= (before * 1000).rounded(.down) - 1)
        #expect(Double(now) <= (after * 1000).rounded(.up) + 1)
        #expect(try await value(.clock, as: (any Clock).self) is LiveClock)
    }

    @Test("a live sleep waits at least its duration")
    func liveSleepWaits() async throws {
        let started = ContinuousClock.now
        _ = try await run(.sleep(for: .milliseconds(20)))
        #expect(ContinuousClock.now - started >= .milliseconds(20))
    }

    @Test("interrupting a live sleep cancels its timer at once")
    func liveSleepIsInterruptible() async throws {
        let started = ContinuousClock.now
        let exit = await runExit(
            Effect.sleep(for: .seconds(3600)).forkChild()
                .flatMap(as: Fiber.self) { fiber in Effect.yieldNow.andThen(fiber.interrupt) }
        )
        #expect(exit.isSuccess)
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test("a live sleep of zero only yields")
    func liveZeroSleep() async throws {
        #expect(try await run(.sleep(for: .zero)) is Void)
        #expect(try Effect.runSync(.sleep(for: .zero)) is Void)
    }

    @Test("Instant measures milliseconds since the epoch, rounding down")
    func instantMilliseconds() {
        #expect(Instant(durationSinceEpoch: .milliseconds(1500)).millisecondsSinceEpoch == 1500)
        #expect(Instant(durationSinceEpoch: .microseconds(1999)).millisecondsSinceEpoch == 1)
        #expect(Instant(durationSinceEpoch: .microseconds(-1)).millisecondsSinceEpoch == -1)
        #expect(Instant.epoch.advanced(by: .seconds(2)).duration(to: .epoch) == .seconds(-2))
        #expect(Instant(millisecondsSinceEpoch: 5) < Instant(millisecondsSinceEpoch: 6))
    }

    @Test("timeout - fails a slow effect with TimeoutError after interrupting it")
    func timeoutFailsSlowEffect() async throws {
        let events = Mutex<[String]>([])
        let slow = Effect.sleep(for: .seconds(2)).ensuring(
            Effect.currentTimeMilliseconds.map { now in
                events.withLock { $0.append("finalized@\(now)") }
            }
        )
        let program = slow.timeout(after: .seconds(1)).exit.forkChild()
            .flatMap(as: Fiber.self) { fiber in
                TestClock.advance(by: .seconds(1)).andThen(fiber.join)
            }
        let exit = try await runTest(program) as! Exit
        #expect(exit.cause?.firstError as? TimeoutError == TimeoutError(duration: .seconds(1)))
        #expect(exit.cause?.hasDefects == false)
        #expect(events.withLock { $0 } == ["finalized@1000"])
    }

    @Test("timeout - passes the value of a fast effect")
    func timeoutPassesFastEffect() async throws {
        let program = Effect.sleep(for: .milliseconds(500)).as("fast")
            .timeout(after: .seconds(1)).forkChild()
            .flatMap(as: Fiber.self) { fiber in
                TestClock.advance(by: .seconds(1)).andThen(fiber.join)
            }
        #expect(try await runTest(program) as? String == "fast")
    }

    @Test("timeout - keeps the effect's own failure")
    func timeoutKeepsFailure() async {
        let exit = await runTestExit(Effect.fail("boom").timeout(after: .seconds(1)))
        #expect(exit.cause?.firstError as? String == "boom")
    }

    @Test("timeoutOrNil - succeeds with nil when the effect is late")
    func timeoutOrNilLate() async throws {
        let program = Effect.never.timeoutOrNil(after: .seconds(1)).forkChild()
            .flatMap(as: Fiber.self) { fiber in
                TestClock.advance(by: .seconds(1)).andThen(fiber.join)
            }
        let value = try Box(try await runTest(program)).unbox(as: Any?.self)
        #expect(value == nil)
    }

    @Test("timeoutOrNil - succeeds with the value when the effect is on time")
    func timeoutOrNilOnTime() async throws {
        let value = try await runTest(Effect.succeed(7).timeoutOrNil(after: .seconds(1)))
        #expect(value as? Int == 7)
    }

    @Test("TimeoutError describes its deadline")
    func timeoutErrorDescription() {
        #expect(
            TimeoutError(duration: .seconds(1)).description
                == "Operation timed out after 1.0 seconds"
        )
    }
}
