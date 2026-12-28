import Effect
import EffectTesting
import Testing

/// `runEffectTest`, `TestRandom`, `TestLogger` and `TestExecutor` through the typed API.
@Suite("Test runtime")
struct RuntimeTests {
    @Test("runEffectTest returns the value of a successful effect")
    func returnsValue() async throws {
        #expect(try await runEffectTest(Effect.succeed(1).map { $0 + 1 }) == 2)
    }

    @Test("runEffectTest throws the typed failure of a failed effect, as Effect.run does")
    func throwsTypedFailure() async {
        await #expect(throws: TestError("e")) {
            try await runEffectTest(Effect<Int, TestError, NoRequirements>.fail(TestError("e")))
        }
        await #expect(throws: CancellationError.self) {
            try await runEffectTest(Effect<Int, Never, NoRequirements>.interrupt)
        }
        await #expect(throws: CauseError<Never>.self) {
            try await runEffectTest(Effect<Int, Never, NoRequirements>.die(TestError("d")))
        }
    }

    @Test("each runtime starts its clock at the epoch")
    func clockStartsAtEpoch() async throws {
        let first = try await runEffectTest(
            TestClock.advance(by: .seconds(5)).andThen(Effect.currentTime)
        )
        let second = try await runEffectTest(Effect.currentTime)
        #expect(first == Instant(millisecondsSinceEpoch: 5000))
        #expect(second == .epoch)
    }

    @Test("fed values come out first, in order, then seeded draws")
    func fedValuesComeFirst() async throws {
        let (int, double, bool, seeded) = try await runEffectTest(
            TestRandom.feedInts([7])
                .andThen(TestRandom.feedDoubles([0.25]))
                .andThen(TestRandom.feedBooleans([true]))
                .andThen(
                    Effect.all(Effect.randomInt, Effect.randomDouble, Effect.randomBool, .randomInt)
                )
        )
        #expect(int == 7)
        #expect(double == 0.25)
        #expect(bool)
        #expect(seeded == SeededRandom(seed: 0).nextInt())
    }

    @Test("current succeeds with the runtime's generator, which the random effects draw from")
    func currentRandomIsTheRuntimeGenerator() async throws {
        let draw = try await runEffectTest(
            TestRandom.current.map { $0.feed(ints: [42]) }.andThen(Effect.randomInt)
        )
        #expect(draw == 42)
    }

    @Test("feeding outside a test runtime dies naming the problem")
    func feedOutsideTestRuntime() async {
        let exit = await Effect.runExit(TestRandom.feedInts([1]))
        #expect(exit.cause?.firstDefect?.description.contains("TestRandom") == true)
    }

    @Test("captures level, message, annotations, spans and a typed cause")
    func capturesStructuredEntries() async throws {
        let entries = try await runEffectTest(
            Effect.logError("failed", Cause<TestError>.failure(TestError("boom")))
                .annotateLogs("request", "42")
                .withLogSpan("checkout")
                .andThen(Effect.logDebug("details"))
                .andThen(TestLogger.capturedEntries)
        )
        #expect(entries.count == 2)
        #expect(entries[0].level == .error)
        #expect(entries[0].message == "failed")
        #expect(entries[0].cause.firstError as? TestError == TestError("boom"))
        #expect(entries[0].annotations["request"] as? String == "42")
        #expect(entries[0].spans.map(\.label) == ["checkout"])
        #expect(entries[1].level == .debug)
        #expect(entries[1].annotations.isEmpty)
    }

    @Test("reading the captured entries outside a test runtime dies naming the problem")
    func capturedEntriesOutsideTestRuntime() async {
        let exit = await Effect.runExit(TestLogger.capturedEntries)
        #expect(exit.cause?.firstDefect?.description.contains("TestLogger") == true)
    }

    @Test("drainUntilQuiescent waits until every other fiber has finished or suspended")
    func drainWaitsForSettledFibers() async throws {
        let events = Events()
        let executor = TestExecutor()
        let worker: @Sendable (String) -> Effect<Void, Never, NoRequirements> = { label in
            Effect.yield().andThen(Effect.yield()).andThen(events.record(label))
                .andThen(Effect<Void, Never, NoRequirements>.never)
                .forkChild().asVoid
        }
        let recorded = try await Effect.run(
            worker("a").andThen(worker("b"))
                .andThen(executor.drainUntilQuiescent())
                .map { events.entries.sorted() }
                .providingReference(References.Scheduler.self, Scheduler(executor: executor))
        )
        #expect(recorded == ["a", "b"])
        #expect(executor.isQuiescent)
    }

    @Test("TestRandom.layer replaces the generator with a fresh seeded test generator")
    func testRandomLayer() async throws {
        let (seeded, fed) = try await Effect.run(
            Effect.all(
                Effect.randomInt,
                TestRandom.feedInts([9]).andThen(Effect.randomInt)
            )
            .providing(TestRandom.layer(seed: 5))
        )
        #expect(seeded == SeededRandom(seed: 5).nextInt())
        #expect(fed == 9)
    }
}
