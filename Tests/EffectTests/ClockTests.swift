import Effect
import EffectTesting
import Synchronization
import Testing

/// The typed side of Effect 4.1.7's clock and timeout tests (`Effect.test.ts` `timeout`,
/// `timeoutOption`): what the failure type of a timed effect is, and that typed clocks are the
/// clocks the runtime sleeps on.
@Suite("Clock and timeouts")
struct ClockTests {
    @Test("timeout interrupts the effect")
    func timeoutInterrupts() async throws {
        let interrupted = Mutex(false)
        let timed: Effect<Int, TimeoutError, NoRequirements> =
            Effect<Int, Never, NoRequirements>.never
            .onInterrupt { _ in .sync { interrupted.withLock { $0 = true } } }
            .timeout(after: .milliseconds(10))
        let exit = try await runEffectTest(
            timed.exit.forkChild()
                .flatMap { fiber in
                    TestClock.advance(by: .milliseconds(10)).andThen(fiber.join)
                }
        )
        #expect(exit.cause?.firstError == TimeoutError(duration: .milliseconds(10)))
        #expect(interrupted.withLock { $0 })
    }

    @Test("timeout produces a useful error message")
    func timeoutMessage() {
        #expect(
            TimeoutError(duration: .milliseconds(1500)).description
                == "Operation timed out after 1.5 seconds"
        )
    }

    @Test("timeout passes the value of a fast effect, typed")
    func timeoutPassesValue() async throws {
        let value = try await runEffectTest(Effect.succeed(7).timeout(after: .seconds(1)))
        #expect(value == 7)
    }

    @Test("timeout keeps the effect's own failure, widened to any Error")
    func timeoutKeepsOwnFailure() async throws {
        let timed: Effect<Int, any Error, NoRequirements> =
            Effect<Int, TestError, NoRequirements>.fail(TestError("e"))
            .timeout(after: .seconds(1))
        let exit = try await runEffectTest(timed.exit)
        #expect(exit.cause?.firstError as? TestError == TestError("e"))

        let late: Effect<Int, any Error, NoRequirements> =
            Effect<Int, TestError, NoRequirements>.never.timeout(after: .seconds(1))
        let lateExit = try await runEffectTest(
            late.exit.forkChild()
                .flatMap { fiber in TestClock.advance(by: .seconds(1)).andThen(fiber.join) }
        )
        #expect(lateExit.cause?.firstError as? TimeoutError == TimeoutError(duration: .seconds(1)))
    }

    @Test("timeout of an effect that already times out stays a TimeoutError")
    func nestedTimeouts() async throws {
        let timed: Effect<Int, TimeoutError, NoRequirements> =
            Effect<Int, Never, NoRequirements>.never
            .timeout(after: .seconds(2))
            .timeout(after: .seconds(1))
        let exit = try await runEffectTest(
            timed.exit.forkChild()
                .flatMap { fiber in TestClock.advance(by: .seconds(3)).andThen(fiber.join) }
        )
        #expect(exit.cause?.firstError == TimeoutError(duration: .seconds(1)))
    }

    @Test("timeoutOption - timeout a long computation")
    func timeoutOrNilWhenLate() async throws {
        let timed: Effect<Bool?, TestError, NoRequirements> =
            Effect<Void, TestError, NoRequirements>.sleep(for: .seconds(60))
            .as(true)
            .timeoutOrNil(after: .milliseconds(10))
        let result = try await runEffectTest(
            timed.forkChild()
                .flatMap { fiber in
                    TestClock.advance(by: .milliseconds(10)).andThen(fiber.join)
                }
        )
        #expect(result == nil)
        #expect(try await runEffectTest(Effect.succeed(1).timeoutOrNil(after: .seconds(1))) == 1)
    }

    @Test("a typed clock provided as References.Clock is the clock effects read and sleep on")
    func typedClockIsTheFiberClock() async throws {
        let clock = FixedClock(now: Instant(millisecondsSinceEpoch: 42))
        let (now, millis, same) = try await Effect.run(
            Effect.sleep(for: .seconds(5))
                .andThen(Effect.all(Effect.currentTime, .currentTimeMilliseconds, .clock))
                .map { now, millis, current in (now, millis, current as? FixedClock === clock) }
                .providingReference(References.Clock.self, clock)
        )
        #expect(now == Instant(millisecondsSinceEpoch: 42))
        #expect(millis == 42)
        #expect(same)
        #expect(clock.sleeps == [.seconds(5)])
    }

    @Test("the clock reference defaults to the live clock")
    func defaultClock() async throws {
        #expect(References.Clock.defaultValue is LiveClock)
        #expect(try await Effect.run(Effect.clock.map { $0 is LiveClock }))
    }

    @Test("Instant measures milliseconds since the epoch, rounding down")
    func instantMilliseconds() {
        #expect(Instant(durationSinceEpoch: .microseconds(1500)).millisecondsSinceEpoch == 1)
        #expect(Instant(durationSinceEpoch: .microseconds(-1500)).millisecondsSinceEpoch == -2)
        #expect(Instant.epoch.advanced(by: .seconds(1)).duration(to: .epoch) == .seconds(-1))
        #expect(Instant.epoch < Instant(millisecondsSinceEpoch: 1))
    }
}

/// A clock whose time stands still and whose sleeps return at once, recording their durations.
private final class FixedClock: Clock {
    let now: Instant
    private let recorded = Mutex<[Duration]>([])

    init(now: Instant) {
        self.now = now
    }

    var sleeps: [Duration] { recorded.withLock { $0 } }

    func sleep(for duration: Duration) -> Effect<Void, Never, NoRequirements> {
        .sync { self.recorded.withLock { $0.append(duration) } }
    }
}
