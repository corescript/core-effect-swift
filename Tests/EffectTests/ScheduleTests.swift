import Effect
import EffectTesting
import Testing

/// The typed side of Effect 4.1.7 `packages/effect/test/Schedule.test.ts` and the `repeat` and
/// `retry` tests of `Effect.test.ts`: a schedule's input is the value `repeat` or the typed
/// failure `retry` feeds it, its outputs and `Metadata` are typed, and a schedule's own failure
/// is a typed failure of the repetition.
@Suite("Schedule")
struct ScheduleTests {
    /// An effect that counts its runs in `runs` and fails with the count.
    private static func failing(_ runs: RunCounter) -> Effect<Never, TestError, NoRequirements> {
        .suspend { .fail(TestError("\(runs.increment())")) }
    }

    @Test("retry/schedule - retries according to the specified schedule")
    func retryRecurs() async throws {
        let runs = RunCounter()
        let exit = try await runToCompletion(Self.failing(runs).retry(.recurs(3)))
        #expect(runs.value == 4)
        #expect(exit.cause?.firstError == TestError("4"))
    }

    @Test("retry(times:) reruns a failing effect at most that many times, typed")
    func retryTimes() async throws {
        let runs = RunCounter()
        let exit = try await runToCompletion(Self.failing(runs).retry(times: 2))
        #expect(runs.value == 3)
        #expect(exit.cause?.firstError == TestError("3"))
    }

    @Test("retry/schedule - with while")
    func retryWhileSeesTypedFailures() async throws {
        let runs = RunCounter()
        let exit = try await runToCompletion(
            Self.failing(runs).retry(Schedule.recurs(3).while { $0.input != TestError("3") })
        )
        #expect(runs.value == 3)
        #expect(exit.cause?.firstError == TestError("3"))
    }

    @Test("retry/schedule - while errors")
    func retryScheduleFailure() async throws {
        let runs = RunCounter()
        let schedule: Schedule<Int, TestError, TestError, NoRequirements> = .recurs(3)
            .while(effect: { _ in .fail(TestError("boom")) })
        let exit = try await runToCompletion(Self.failing(runs).retry(schedule))
        #expect(runs.value == 1)
        #expect(exit.cause?.firstError == TestError("boom"))
    }

    @Test("retry - exponential backs off")
    func retryExponential() async throws {
        let times = Observed<Int>()
        let attempt = Effect.currentTimeMilliseconds.map { times.append($0) }
            .andThen(Effect<Void, TestError, NoRequirements>.fail(TestError("down")))
        let exit = try await runToCompletion(
            attempt.retry(.exponential(base: .milliseconds(100)).upTo(times: 3))
        )
        #expect(times.values == [0, 100, 300, 700])
        #expect(exit.cause?.firstError == TestError("down"))
    }

    @Test("repeat/schedule - repeats according to the specified schedule")
    func repeatRecurs() async throws {
        let runs = RunCounter()
        let output = try await runToCompletion(Effect.sync { runs.increment() }.repeat(.recurs(3)))
        #expect(output.value == 3)
        #expect(runs.value == 4)
    }

    @Test("repeat/times")
    func repeatTimes() async throws {
        let runs = RunCounter()
        let exit = try await runToCompletion(Effect.sync { runs.increment() }.repeat(times: 2))
        #expect(exit.value == 3)
        #expect(runs.value == 3)
    }

    @Test("repeat - the schedule's input is each run's value")
    func repeatFeedsValues() async throws {
        let runs = RunCounter()
        let exit = try await runToCompletion(
            Effect.sync { runs.increment() }.repeat(
                Schedule.forever.passthrough().while { $0.input < 3 }
            )
        )
        #expect(exit.value == 3)
    }

    @Test("repeat - collectOutputs gathers every output")
    func collectOutputs() async throws {
        let exit = try await runToCompletion(
            Effect.void.repeat(Schedule.recurs(3).collectOutputs())
        )
        #expect(exit.value == [0, 1, 2, 3])
    }

    @Test("repeat - unfold, linear and identity")
    func otherConstructors() async throws {
        let unfolded = try await runToCompletion(
            Effect.void.repeat(Schedule.unfold(1) { $0 * 2 }.upTo(times: 3))
        )
        #expect(unfolded.value == 8)
        let echoed = try await runToCompletion(
            Effect.succeed("echo").repeat(Schedule.identity.upTo(times: 1))
        )
        #expect(echoed.value == "echo")
        let times = Observed<Int>()
        _ = try await runToCompletion(
            Effect.currentTimeMilliseconds.map { times.append($0) }
                .repeat(Schedule.linear(base: .milliseconds(100)).upTo(times: 3))
        )
        #expect(times.values == [0, 100, 300, 600])
    }

    @Test("max - outputs the slowest schedule duration")
    func maxOfDifferentOutputs() async throws {
        let schedule: Schedule<Duration, Void, Never, NoRequirements> = .max(
            .fixed(every: .seconds(5)),
            .exponential(base: .seconds(5)),
            .spaced(by: .seconds(10))
        )
        let results = try await steps(schedule, [(0, ()), (0, ()), (0, ())])
        #expect(
            results == [
                "recur(10.0 seconds, 10.0 seconds)", "recur(10.0 seconds, 10.0 seconds)",
                "recur(20.0 seconds, 20.0 seconds)",
            ]
        )
    }

    @Test("min - continues after a schedule completes")
    func minContinues() async throws {
        let schedule: Schedule<Duration, Void, Never, NoRequirements> = .min(
            .fromDelay(.seconds(1)),
            .spaced(by: .seconds(5))
        )
        let results = try await steps(schedule, [(0, ()), (0, ())])
        #expect(results == ["recur(1.0 seconds, 1.0 seconds)", "recur(5.0 seconds, 5.0 seconds)"])
    }

    @Test("concatResult - wraps self outputs as Failure and other outputs as Success")
    func concatResultWraps() async throws {
        let schedule = Schedule<String, String, Never, NoRequirements>.identity.upTo(times: 2)
            .concatResult(.identity)
        let outputs = Observed<
            Schedule<String, String, Never, NoRequirements>.ConcatOutput<String>
        >()
        _ = try await steps(
            schedule.tap { metadata in .sync { outputs.append(metadata.output) } },
            [(0, "left-1"), (0, "left-2"), (0, "right-1")]
        )
        #expect(outputs.values == [.first("left-1"), .first("left-2"), .second("right-1")])
    }

    @Test("tap - provides full metadata")
    func tapMetadata() async throws {
        let observed = Observed<Schedule<Int, String, Never, NoRequirements>.Metadata>()
        let schedule = Schedule<Int, String, Never, NoRequirements>.spaced(by: .milliseconds(250))
            .tap { metadata in .sync { observed.append(metadata) } }
        let results = try await steps(schedule, [(1000, "a"), (1250, "b")])
        #expect(results == ["recur(0, 0.25 seconds)", "recur(1, 0.25 seconds)"])
        let metadata = observed.values
        #expect(metadata.map(\.input) == ["a", "b"])
        #expect(metadata.map(\.output) == [0, 1])
        #expect(metadata.map(\.attempt) == [1, 2])
        #expect(
            metadata.map(\.start) == [
                Instant(millisecondsSinceEpoch: 1000), .init(millisecondsSinceEpoch: 1000),
            ]
        )
        #expect(metadata.map(\.elapsed) == [.zero, .milliseconds(250)])
        #expect(metadata.map(\.elapsedSincePrevious) == [.zero, .milliseconds(250)])
    }

    @Test("fromStep - a typed step recurs with a delay or stops with Done")
    func fromStep() async throws {
        let countdown = Schedule<Int, Int, Never, NoRequirements>.fromStep(
            .sync {
                { _, input in
                    .succeed(input > 0 ? .success((input, .seconds(input))) : .failure(Done(input)))
                }
            }
        )
        let results = try await steps(countdown, [(0, 2), (0, 0)])
        #expect(results == ["recur(2, 2.0 seconds)", "done(0)"])
    }

    @Test("toStepWithSleep - sleeps for each delay and stops with Done")
    func toStepWithSleep() async throws {
        let pulls = try await runEffectTest(
            Schedule<Int, String, Never, NoRequirements>.recurs(1).toStepWithSleep()
                .flatMap { pull in Effect.all(pull("first"), pull("second")) }
        )
        #expect(try pulls.0.get() == 0)
        guard case .failure(let done) = pulls.1 else {
            Issue.record("The second pull recurred instead of stopping.")
            return
        }
        #expect(done.value == 1)
    }

    @Test("cron - an invalid expression fails the first step with a typed CronParseError")
    func invalidCron() async throws {
        let exit = try await runToCompletion(
            Effect.void.widenFailure(to: CronParseError.self).repeat(.cron("not a cron"))
        )
        #expect(exit.cause?.firstError?.message == "Invalid number of segments in cron expression")
        let cron = try Cron.parse("0 9 * * MON")
        #expect(cron.weekdays == [1])
        #expect(throws: CronParseError.self) { try Cron.parse("61 * * * *") }
    }
}

extension Exit {
    /// The success value, or `nil` for a failure.
    fileprivate var value: Success? {
        guard case .success(let value) = self else { return nil }
        return value
    }
}
