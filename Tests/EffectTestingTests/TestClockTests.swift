import Effect
import EffectTesting
import Testing

/// The typed side of Effect 4.1.7 `packages/effect/test/TestClock.test.ts`.
///
/// `TestClock`'s effects are `Effect<Void, Never, NoRequirements>`, so they compose with any
/// effect, and a typed test clock is the very clock the runtime sleeps on.
@Suite("TestClock")
struct TestClockTests {
    @Test("sleep - delays effects until time is adjusted")
    func sleepDelaysUntilAdjusted() async throws {
        let polls = try await runEffectTest(
            Effect.sleep(for: .seconds(36_000)).forkChild()
                .flatMap { fiber in
                    TestClock.advance(by: .seconds(32_400)).map { fiber.poll() }
                        .flatMap { beforeDeadline in
                            TestClock.advance(by: .seconds(39_600))
                                .map { [beforeDeadline, fiber.poll()] }
                        }
                }
        )
        #expect(polls[0] == nil)
        #expect(polls[1]?.isSuccess == true)
    }

    @Test("adjust - advances time to intermediate sleep deadlines")
    func adjustStopsAtDeadlines() async throws {
        let events = Events()
        let now = try await runEffectTest(
            Effect.sleep(for: .seconds(1)).andThen(events.recordTime("woke")).forkChild()
                .andThen(TestClock.advance(by: .seconds(2)))
                .andThen(Effect.currentTimeMilliseconds)
        )
        #expect(events.entries == ["woke@1000"])
        #expect(now == 2000)
    }

    @Test("setTime - moving the clock back wakes no one")
    func setTimeBackwards() async throws {
        let (now, asleep) = try await runEffectTest(
            TestClock.setTime(to: Instant(millisecondsSinceEpoch: 2000))
                .andThen(Effect.sleep(for: .seconds(1)).forkChild())
                .flatMap { fiber in
                    TestClock.setTime(to: Instant(millisecondsSinceEpoch: 500))
                        .andThen(Effect.currentTimeMilliseconds)
                        .map { now in (now, fiber.poll() == nil) }
                }
        )
        #expect(now == 500)
        #expect(asleep)
    }

    @Test("chained sleeps fire at exact virtual ticks")
    func chainedSleeps() async throws {
        let events = Events()
        try await runEffectTest(
            events.recordTime("tick").andThen(Effect.sleep(for: .seconds(1))).repeat(times: 3)
                .forkChild()
                .andThen(TestClock.advance(by: .seconds(10)))
        )
        #expect(events.entries == ["tick@0", "tick@1000", "tick@2000", "tick@3000"])
    }

    @Test("advance outside a test runtime dies naming the problem")
    func advanceOutsideTestRuntime() async {
        let exit = await Effect.runExit(TestClock.advance(by: .seconds(1)))
        let defect = exit.cause?.firstDefect
        #expect(defect?.description.contains("outside a test runtime") == true)
    }

    @Test("withLive runs an effect on the live clock")
    func withLiveUsesLiveClock() async throws {
        let isLive = try await runEffectTest(
            TestClock.withLive(Effect.clock.map { $0 is LiveClock })
        )
        #expect(isLive)
    }

    @Test("a typed test clock provided as the clock is the one the test runtime advances")
    func providedTestClockIsTheRuntimeClock() async throws {
        let clock = TestClock(initialTime: Instant(millisecondsSinceEpoch: 5000))
        let now = try await runEffectTest(
            TestClock.advance(by: .seconds(1)).andThen(Effect.currentTimeMilliseconds)
                .providingReference(References.Clock.self, clock)
        )
        #expect(now == 6000)
        #expect(clock.now == Instant(millisecondsSinceEpoch: 6000))
        #expect(clock.pendingDeadlines.isEmpty)
    }

    @Test("current succeeds with the runtime's clock, which a sleep registers on")
    func currentClockSeesSleepers() async throws {
        let deadlines = try await runEffectTest(
            Effect.sleep(for: .seconds(3)).forkChild()
                .andThen(TestClock.advance(by: .zero))
                .andThen(TestClock.current)
                .map { clock in clock.pendingDeadlines }
        )
        #expect(deadlines == [Instant(millisecondsSinceEpoch: 3000)])
    }

    @Test("layer starts the clock at its initial time and keeps the replaced clock as live")
    func layerStartsAtInitialTime() async throws {
        let (now, liveIsLive) = try await runEffectTest(
            Effect.all(Effect.currentTimeMilliseconds, TestClock.current.map { $0.liveClock })
                .map { now, live in (now, live is LiveClock) }
                .providing(TestClock.layer(initialTime: Instant(millisecondsSinceEpoch: 5000)))
        )
        #expect(now == 5000)
        #expect(liveIsLive)
    }

    @Test("under layer, advance wakes the fibers forked beneath it outside runEffectTest")
    func layerAdvancesOutsideTestRuntime() async throws {
        let events = Events()
        try await Effect.run(
            Effect.sleep(for: .seconds(60)).andThen(events.recordTime("woke")).forkChild()
                .flatMap { fiber in TestClock.advance(by: .seconds(60)).andThen(fiber.join) }
                .providing(TestClock.layer())
        )
        #expect(events.entries == ["woke@60000"])
    }
}
