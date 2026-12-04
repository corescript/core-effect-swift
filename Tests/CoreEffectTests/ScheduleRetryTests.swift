import CoreEffect
import CoreEffectTesting
import Synchronization
import Testing

/// CS-0001 gate 1: `retry` and `repeat` with every schedule kind, on virtual time.
@Suite("Schedule retry and repeat")
struct ScheduleRetryTests {
    /// The virtual times, in milliseconds, at which an always-failing effect ran while it was
    /// retried with `schedule`, and the error it finally failed with.
    private static func attempts(_ schedule: Schedule) async throws -> ([Int], String?) {
        let times = Mutex<[Int]>([])
        let attempt = Effect.currentTimeMilliseconds
            .flatMap { now in
                times.withLock { $0.append(now as! Int) }
                return .fail("down")
            }
        let exit: Exit = try await runToCompletion(attempt.retry(schedule).exit)
        return (times.withLock { $0 }, exit.cause?.firstError as? String)
    }

    @Test("retry - exponential backs off")
    func retryExponential() async throws {
        let (times, error) = try await Self.attempts(
            Schedule.exponential(base: .milliseconds(100)).upTo(times: 3)
        )
        #expect(times == [0, 100, 300, 700])
        #expect(error == "down")
    }

    @Test("retry - spaced waits between attempts")
    func retrySpaced() async throws {
        let (times, _) = try await Self.attempts(Schedule.spaced(by: .seconds(1)).upTo(times: 3))
        #expect(times == [0, 1000, 2000, 3000])
    }

    @Test("retry - fixed keeps to its interval")
    func retryFixed() async throws {
        let (times, _) = try await Self.attempts(Schedule.fixed(every: .seconds(1)).upTo(times: 3))
        #expect(times == [0, 1000, 2000, 3000])
    }

    @Test("retry - fibonacci grows its delays")
    func retryFibonacci() async throws {
        let (times, _) = try await Self.attempts(
            Schedule.fibonacci(base: .milliseconds(100)).upTo(times: 5)
        )
        #expect(times == [0, 100, 200, 400, 700, 1200])
    }

    @Test("retry - jittered stays within 80%-120% of each delay")
    func retryJittered() async throws {
        let (times, _) = try await Self.attempts(
            Schedule.spaced(by: .seconds(1)).jittered().upTo(times: 5)
        )
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
        #expect(gaps.count == 5)
        #expect(gaps.allSatisfy { (800...1200).contains($0) })
    }

    @Test("retry - while stops when its predicate fails")
    func retryWhile() async throws {
        let (times, error) = try await Self.attempts(
            Schedule.spaced(by: .seconds(1)).while {
                ($0.input as? String) == "down" && $0.attempt < 3
            }
        )
        #expect(times == [0, 1000, 2000])
        #expect(error == "down")
    }

    @Test("retry - max waits for the slower schedule and stops with the first")
    func retryMax() async throws {
        let (times, _) = try await Self.attempts(
            Schedule.max([.spaced(by: .seconds(1)), .spaced(by: .seconds(2)), .recurs(2)])
        )
        #expect(times == [0, 2000, 4000])
    }

    @Test("retry - min takes the faster schedule until both stop")
    func retryMin() async throws {
        let (times, _) = try await Self.attempts(
            Schedule.min([
                Schedule.spaced(by: .seconds(1)).upTo(times: 2),
                Schedule.spaced(by: .seconds(3)).upTo(times: 3),
            ])
        )
        #expect(times == [0, 1000, 2000, 5000])
    }

    @Test("retry - concat runs one schedule after the other")
    func retryConcat() async throws {
        let (times, _) = try await Self.attempts(
            Schedule.spaced(by: .seconds(1)).upTo(times: 2)
                .concat(Schedule.spaced(by: .seconds(5)).upTo(times: 2))
        )
        #expect(times == [0, 1000, 2000, 7000, 12000])
    }

    @Test("retry - succeeds after transient failures")
    func retrySucceeds() async throws {
        let attempts = Mutex(0)
        let flaky = Effect.suspend {
            let attempt = attempts.withLock {
                $0 += 1
                return $0
            }
            return attempt < 3 ? .fail("flaky") : .succeed("ok")
        }
        #expect(try await runToCompletion(flaky.retry(times: 5), as: String.self) == "ok")
        #expect(attempts.withLock { $0 } == 3)
    }

    @Test("retry - does not retry defects")
    func retrySkipsDefects() async throws {
        let attempts = Mutex(0)
        let buggy = Effect.suspend {
            attempts.withLock { $0 += 1 }
            return .die("bug")
        }
        let exit: Exit = try await runToCompletion(buggy.retry(.recurs(3)).exit)
        #expect(exit.cause?.firstDefect as? String == "bug")
        #expect(attempts.withLock { $0 } == 1)
    }

    @Test("retry - interrupting a retry during its sleep stops it")
    func retryInterruptedWhileSleeping() async throws {
        let attempts = Mutex(0)
        let failing = Effect.suspend {
            attempts.withLock { $0 += 1 }
            return .fail("down")
        }
        let program = failing.retry(.spaced(by: .seconds(10))).forkChild()
            .flatMap(as: Fiber.self) { fiber in
                TestClock.advance(by: .seconds(15)).andThen(fiber.interrupt)
            }
            .flatMap(as: Exit.self) { exit in
                TestClock.current.map {
                    ($0 as! TestClock).pendingDeadlines.isEmpty && exit.hasInterrupts
                }
            }
        #expect(try await runTest(program) as? Bool == true)
        #expect(attempts.withLock { $0 } == 2)
    }

    @Test("repeat - recurs runs once plus n and outputs the count")
    func repeatRecurs() async throws {
        let runs = Mutex(0)
        let output = try await runToCompletion(
            Effect.sync { runs.withLock { $0 += 1 } }.repeat(.recurs(3)),
            as: Int.self
        )
        #expect(output == 3)
        #expect(runs.withLock { $0 } == 4)
    }

    @Test("repeat - times succeeds with the last run's value")
    func repeatTimes() async throws {
        let runs = Mutex(0)
        let output = try await runToCompletion(
            Effect.sync {
                runs.withLock {
                    $0 += 1
                    return $0
                }
            }.repeat(times: 2),
            as: Int.self
        )
        #expect(output == 3)
    }

    @Test("repeat - stops at the first failure")
    func repeatStopsAtFailure() async throws {
        let runs = Mutex(0)
        let effect = Effect.suspend {
            let run = runs.withLock {
                $0 += 1
                return $0
            }
            return run < 3 ? .void : .fail("stopped")
        }
        let exit: Exit = try await runToCompletion(effect.repeat(.recurs(10)).exit)
        #expect(exit.cause?.firstError as? String == "stopped")
        #expect(runs.withLock { $0 } == 3)
    }

    @Test("repeat - each run sees the metadata of the step that led to it")
    func repeatProvidesMetadata() async throws {
        let attempts = Mutex<[Int]>([])
        let effect = Effect.reference(Schedule.currentMetadata)
            .map { metadata in
                attempts.withLock { $0.append((metadata as! Schedule.Metadata).attempt) }
            }
        let _: Any = try await runToCompletion(effect.repeat(.recurs(2)))
        #expect(attempts.withLock { $0 } == [0, 1, 2])
    }

    @Test("repeat - collectOutputs gathers every output")
    func repeatCollectOutputs() async throws {
        let outputs = try await runToCompletion(
            Effect.void.repeat(Schedule.recurs(3).collectOutputs()),
            as: [Any].self
        )
        #expect(outputs.compactMap { $0 as? Int } == [0, 1, 2, 3])
    }

    @Test("repeat - unfold, linear and identity")
    func repeatOtherConstructors() async throws {
        let unfolded = try await runToCompletion(
            Effect.void.repeat(Schedule.unfold(1) { ($0 as! Int) * 2 }.upTo(times: 3)),
            as: Int.self
        )
        #expect(unfolded == 8)
        let times = Mutex<[Int]>([])
        let record = Effect.currentTimeMilliseconds.map { now in
            times.withLock { $0.append(now as! Int) }
        }
        let _: Any = try await runToCompletion(
            record.repeat(Schedule.linear(base: .milliseconds(100)).upTo(times: 3))
        )
        #expect(times.withLock { $0 } == [0, 100, 300, 600])
        let echoed = try await runToCompletion(
            Effect.succeed("echo").repeat(Schedule.identity.upTo(times: 1)),
            as: String.self
        )
        #expect(echoed == "echo")
    }

    @Test("a schedule that fails to start fails the repetition")
    func failingScheduleStart() async {
        let schedule = Schedule.fromStep(.fail("no step"))
        let exit = await runTestExit(Effect.void.repeat(schedule))
        #expect(exit.cause?.firstError as? String == "no step")
    }
}
