import CoreEffect
import CoreEffectTesting
import Synchronization
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/TestClock.test.ts`, plus the CS-0001 gate-1
/// checks of virtual time.
@Suite("TestClock")
struct TestClockTests {
    @Test("sleep - does not require passage of wall time")
    func sleepNeedsNoWallTime() async throws {
        let elapsed = Mutex(false)
        let started = ContinuousClock.now
        _ = try await runTest(
            Effect.sleep(for: .seconds(36_000)).andThen(.sync { elapsed.withLock { $0 = true } })
                .forkChild()
                .then { TestClock.advance(by: .seconds(39_600)) }
        )
        #expect(elapsed.withLock { $0 })
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    @Test("sleep - delays effects until time is adjusted")
    func sleepDelaysUntilAdjusted() async throws {
        let polls = try await testValue(
            Effect.sleep(for: .seconds(36_000)).forkChild()
                .flatMap(as: Fiber.self) { fiber in
                    TestClock.advance(by: .seconds(32_400))
                        .map { _ in fiber.poll() as Any }
                        .flatMap(as: Exit?.self) { beforeDeadline in
                            TestClock.advance(by: .seconds(39_600))
                                .map { _ in [beforeDeadline, fiber.poll()] }
                        }
                },
            as: [Exit?].self
        )
        #expect(polls[0] == nil)
        #expect(polls[1]?.isVoidSuccess == true)
    }

    @Test("sleep - preserves interruption masking in a finalizer on first use")
    func sleepInFinalizer() async throws {
        let events = Events()
        let cleanup = events.record("cleanup started")
            .andThen(.sleep(for: .seconds(1)))
            .andThen(events.record("cleanup finished"))
        let program = Effect.never.ensuring(cleanup)
            .forkChild(options: ForkOptions(startsImmediately: true))
            .flatMap(as: Fiber.self) { fiber in
                fiber.interruptSync(as: nil)
                return Effect.yieldNow
                    .flatMap { _ in
                        let midway = (events.entries, fiber.poll() == nil)
                        return TestClock.advance(by: .seconds(1))
                            .andThen(fiber.await)
                            .map { _ in midway }
                    }
            }
        let (midway, running) = try await testValue(program, as: ([String], Bool).self)
        #expect(midway == ["cleanup started"])
        #expect(running)
        #expect(events.entries == ["cleanup started", "cleanup finished"])
    }

    @Test("sleep - handles multiple sleeps")
    func multipleSleeps() async throws {
        let message = Mutex("")
        let append: @Sendable (String) -> Effect = { text in
            .sync { message.withLock { $0 += text } }
        }
        let snapshots = try await testValue(
            Effect.scoped(
                Effect.sleep(for: .seconds(3 * 3600)).andThen(append("World!")).forkScoped()
                    .then {
                        Effect.sleep(for: .seconds(3600)).andThen(append("Hello, ")).forkScoped()
                    }
                    .then { TestClock.advance(by: .seconds(3600)) }
                    .map { _ in message.withLock { $0 } }
                    .flatMap(as: String.self) { first in
                        TestClock.advance(by: .seconds(4 * 3600))
                            .map { _ in [first, message.withLock { $0 }] }
                    }
            ),
            as: [String].self
        )
        #expect(snapshots == ["Hello, ", "Hello, World!"])
    }

    @Test("sleep - waits the full duration each time a sleep effect runs")
    func sleepWaitsFullDurationEachRun() async throws {
        let sleep = Effect.sleep(for: .seconds(1))
        let round = sleep.forkChild()
            .flatMap(as: Fiber.self) { fiber in
                TestClock.advance(by: .milliseconds(999))
                    .map { _ in fiber.poll() == nil }
                    .flatMap(as: Bool.self) { pending in
                        TestClock.advance(by: .milliseconds(1))
                            .map { _ in pending && fiber.poll()?.isVoidSuccess == true }
                    }
            }
        let results = try await testValue(
            TestClock.advance(by: .seconds(5)).andThen(.all([round, round])),
            as: [Any].self
        )
        #expect(results.compactMap { $0 as? Bool } == [true, true])
    }

    @Test("setTime - sleep correctly handles new set time")
    func setTimeWakesSleepers() async throws {
        let elapsed = Mutex(false)
        _ = try await runTest(
            Effect.sleep(for: .seconds(36_000)).andThen(.sync { elapsed.withLock { $0 = true } })
                .forkChild()
                .then { TestClock.setTime(to: Instant(durationSinceEpoch: .seconds(39_600))) }
        )
        #expect(elapsed.withLock { $0 })
    }

    @Test("setTime - moving the clock back wakes no one")
    func setTimeBackwards() async throws {
        let program = TestClock.setTime(to: Instant(millisecondsSinceEpoch: 2000))
            .andThen(Effect.sleep(for: .seconds(1)).forkChild())
            .flatMap(as: Fiber.self) { fiber in
                TestClock.setTime(to: Instant(millisecondsSinceEpoch: 500))
                    .andThen(Effect.currentTimeMilliseconds)
                    .map { now in (now as! Int, fiber.poll() == nil) }
            }
        let (now, asleep) = try await testValue(program, as: (Int, Bool).self)
        #expect(now == 500)
        #expect(asleep)
    }

    @Test("adjust - advances the wall time")
    func adjustAdvancesTime() async throws {
        let now = try await testValue(
            TestClock.advance(by: .seconds(1)).andThen(.currentTimeMilliseconds),
            as: Int.self
        )
        #expect(now == 1000)
    }

    @Test("adjust - preserves precision for nanosecond durations")
    func adjustPreservesNanoseconds() async throws {
        let now = try await testValue(
            TestClock.advance(by: .nanoseconds(999_999_999_999_999_000)).andThen(.currentTime),
            as: Instant.self
        )
        #expect(now.durationSinceEpoch == .nanoseconds(999_999_999_999_999_000))
    }

    @Test("adjust - advances time to intermediate sleep deadlines")
    func adjustStopsAtDeadlines() async throws {
        let observed = Mutex(0)
        let now = try await testValue(
            Effect.sleep(for: .seconds(1)).andThen(.currentTimeMilliseconds)
                .map { now in observed.withLock { $0 = now as! Int } }
                .forkChild()
                .then { TestClock.advance(by: .seconds(2)) }
                .andThen(.currentTimeMilliseconds),
            as: Int.self
        )
        #expect(observed.withLock { $0 } == 1000)
        #expect(now == 2000)
    }

    @Test("adjust - runs sleeps registered after a yield")
    func adjustRunsSleepsAfterYield() async throws {
        let ticks = Mutex(0)
        let tick = Effect.sleep(for: .seconds(1)).andThen(.sync { ticks.withLock { $0 += 1 } })
            .andThen(.yieldNow)
        _ = try await runTest(
            tick.repeat(.forever).forkChild()
                .flatMap(as: Fiber.self) { fiber in
                    TestClock.advance(by: .seconds(5)).andThen(fiber.interrupt)
                }
        )
        #expect(ticks.withLock { $0 } == 5)
    }

    @Test("setTime - runs sleeps registered after a fork and join")
    func setTimeRunsSleepsAfterForkAndJoin() async throws {
        let ticks = Mutex(0)
        let tick = Effect.sleep(for: .seconds(1)).andThen(.sync { ticks.withLock { $0 += 1 } })
            .andThen(Effect.yieldNow.forkChild().flatMap(as: Fiber.self) { $0.join })
        _ = try await runTest(
            tick.repeat(.forever).forkChild()
                .flatMap(as: Fiber.self) { fiber in
                    TestClock.setTime(to: Instant(millisecondsSinceEpoch: 5000)).andThen(
                        fiber.interrupt
                    )
                }
        )
        #expect(ticks.withLock { $0 } == 5)
    }

    // Upstream observes the clock from a fiber that yields forever, which never lets this
    // runtime settle; a sleeper registered after the cancelled one observes the same thing.
    @Test("adjust - skips the cancelled deadline (interrupted sleep)")
    func adjustSkipsInterruptedSleeper() async throws {
        let events = Events()
        let program = Effect.sleep(for: .seconds(60)).andThen(events.recordTime("cancelled"))
            .forkChild(options: ForkOptions(startsImmediately: true))
            .flatMap(as: Fiber.self) { sleeper in Effect.yieldNow.andThen(sleeper.interrupt) }
            .andThen(TestClock.current)
            .flatMap(as: TestClock.self) { clock in
                let pending = clock.pendingDeadlines
                return Effect.sleep(for: .seconds(90)).andThen(events.recordTime("later"))
                    .forkChild()
                    .then { TestClock.advance(by: .seconds(120)) }
                    .as(pending)
            }
        #expect(try await testValue(program, as: [Instant].self).isEmpty)
        #expect(events.entries == ["later@90000"])
    }

    @Test("adjust - skips the cancelled deadline (timed-out wait)")
    func adjustSkipsTimedOutWait() async throws {
        let program = Effect.yieldNow.timeout(after: .seconds(60))
            .andThen(TestClock.current)
            .map { ($0 as! TestClock).pendingDeadlines }
        #expect(try await testValue(program, as: [Instant].self).isEmpty)
    }

    @Test("adjust - waits for woken fibers when the advancing fiber yields on its operation budget")
    func adjustWaitsUnderSmallBudget() async throws {
        let done = Mutex(false)
        let program = Effect.sleep(for: .seconds(1)).andThen(.yieldNow)
            .andThen(.sync { done.withLock { $0 = true } })
            .forkChild()
            .then { TestClock.advance(by: .seconds(1)) }
            .locally(References.maxOpsBeforeYield, 4)
        _ = try await runTest(program)
        #expect(done.withLock { $0 })
    }

    @Test("adjust - dies with a report when a woken fiber never settles")
    func adjustReportsBusyFibers() async throws {
        let program = Effect.sleep(for: .seconds(1)).andThen(Effect.yieldNow.repeat(.forever))
            .forkChild()
            .then { TestClock.advance(by: .seconds(5)) }
        let exit = await TestRuntime().runExit(program)
        #expect(exit.cause?.firstDefect is NonQuiescentDefect)
    }

    @Test("advance outside a test runtime dies naming the problem")
    func advanceOutsideTestRuntime() async {
        let exit = await Effect.runExit(TestClock.advance(by: .seconds(1)))
        let defect = exit.cause?.firstDefect as? TestRuntimeDefect
        #expect(defect == .notATestClock("LiveClock"))
        #expect(defect?.description.contains("outside a test runtime") == true)
    }

    @Test("advance with a test clock but no test executor dies naming the problem")
    func advanceWithoutTestExecutor() async {
        let program = TestClock.advance(by: .seconds(1))
            .locally(References.clock, TestClock() as any Clock)
        let exit = await Effect.runExit(program)
        #expect(exit.cause?.firstDefect as? TestRuntimeDefect == .notATestExecutor)
    }

    @Test("withLive runs an effect on the live clock")
    func withLiveUsesLiveClock() async throws {
        let program = TestClock.withLive(Effect.clock.map { $0 is LiveClock })
        #expect(try await testValue(program, as: Bool.self))
        let started = ContinuousClock.now
        _ = try await runTest(TestClock.withLive(.sleep(for: .milliseconds(10))))
        #expect(ContinuousClock.now - started >= .milliseconds(10))
    }

    @Test("sleeps due at the same deadline wake in registration order")
    func tiesWakeInRegistrationOrder() async throws {
        let events = Events()
        let sleeper: @Sendable (String) -> Effect = { label in
            Effect.sleep(for: .seconds(1)).andThen(events.record(label)).forkChild()
        }
        _ = try await runTest(
            sleeper("a").then { sleeper("b") }.then { sleeper("c") }
                .then { TestClock.advance(by: .seconds(1)) }
        )
        #expect(events.entries == ["a", "b", "c"])
    }

    @Test("chained sleeps fire at exact virtual ticks")
    func chainedSleeps() async throws {
        let events = Events()
        let ticker = events.recordTime("tick").andThen(.sleep(for: .seconds(1)))
        _ = try await runTest(
            ticker.repeat(times: 3).forkChild()
                .then { TestClock.advance(by: .seconds(10)) }
        )
        #expect(events.entries == ["tick@0", "tick@1000", "tick@2000", "tick@3000"])
    }

    @Test("an hour-long virtual schedule takes no wall-clock time")
    func hourLongScheduleIsInstant() async throws {
        let ticks = Mutex(0)
        let started = ContinuousClock.now
        let count = try await testValue(
            Effect.sync { ticks.withLock { $0 += 1 } }
                .repeat(Schedule.spaced(by: .seconds(1)).upTo(times: 3600))
                .forkChild()
                .flatMap(as: Fiber.self) { fiber in
                    TestClock.advance(by: .seconds(3600)).andThen(fiber.join)
                },
            as: Int.self
        )
        let wallTime = ContinuousClock.now - started
        #expect(count == 3600)
        #expect(ticks.withLock { $0 } == 3601)
        #expect(wallTime < .seconds(10), "an hour of virtual time took \(wallTime)")
    }
}
