import CoreEffect
import CoreEffectTesting
import Synchronization
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Schedule.test.ts`.
@Suite("Schedule")
struct ScheduleTests {
    @Test("during recurs while the duration has not elapsed")
    func duringRecurs() async throws {
        let results = try await steps(.during(.seconds(1)), [(0, ())])
        #expect(results == [.recur("0.0 seconds", .zero)])
    }

    @Test("max - outputs the slowest schedule duration")
    func maxSlowest() async throws {
        let schedule = Schedule.max([
            .fixed(every: .seconds(5)), .exponential(base: .seconds(5)), .spaced(by: .seconds(10)),
        ])
        let delays = try await runDelays(schedule, count: 3)
        #expect(delays == [.seconds(10), .seconds(10), .seconds(20)])
    }

    @Test("max - stops when any schedule completes")
    func maxStops() async throws {
        let schedule = Schedule.max([.fromDelay(.seconds(1)), .spaced(by: .seconds(5))])
        #expect(try await runDelays(schedule, count: 3) == [.seconds(5), .zero])
    }

    @Test("min - outputs the fastest schedule duration")
    func minFastest() async throws {
        let schedule = Schedule.min([
            .fixed(every: .seconds(5)), .exponential(base: .seconds(5)), .spaced(by: .seconds(10)),
        ])
        let delays = try await runDelays(schedule, count: 3)
        #expect(delays == [.seconds(5), .seconds(5), .seconds(5)])
    }

    @Test("min - continues after a schedule completes")
    func minContinues() async throws {
        let schedule = Schedule.min([.fromDelay(.seconds(1)), .spaced(by: .seconds(5))])
        #expect(try await runDelays(schedule, count: 3) == [.seconds(1), .seconds(5), .seconds(5)])
    }

    @Test("concat - sequences self then other and merges their outputs")
    func concatMerges() async throws {
        let left = Schedule.identity.upTo(times: 2).map { "left:\($0.output)" }
        let right = Schedule.identity.map { "right:\($0.output)" }
        let results = try await steps(left.concat(right), [(0, "a"), (0, "b"), (0, "c")])
        #expect(
            results == [.recur("left:a", .zero), .recur("left:b", .zero), .recur("right:c", .zero)]
        )
    }

    @Test("map(effect:) outputs what the effect makes of each step's metadata")
    func mapEffect() async throws {
        let observed = MetadataLog()
        let schedule = Schedule.spaced(by: .milliseconds(250))
            .map(effect: { metadata in
                .sync {
                    observed.append(metadata)
                    return "mapped \(metadata.output)"
                }
            })
        let results = try await steps(schedule, [(1000, "a"), (1250, "b")])
        #expect(
            results == [
                .recur("mapped 0", .milliseconds(250)), .recur("mapped 1", .milliseconds(250)),
            ]
        )
        #expect(observed.entries.count == 2)
    }

    @Test("tap - provides full metadata")
    func tapMetadata() async throws {
        let observed = MetadataLog()
        let schedule = Schedule.spaced(by: .milliseconds(250))
            .tap { metadata in .sync { observed.append(metadata) } }
        let results = try await steps(schedule, [(1000, "a"), (1250, "b")])
        #expect(results == [.recur("0", .milliseconds(250)), .recur("1", .milliseconds(250))])
        ScheduleTests.expectMetadata(observed.entries)
    }

    @Test("modifyDelay - provides full metadata")
    func modifyDelayMetadata() async throws {
        let observed = MetadataLog()
        let schedule = Schedule.spaced(by: .milliseconds(250))
            .modifyDelay { metadata in
                .sync {
                    observed.append(metadata)
                    return metadata.duration + metadata.elapsedSincePrevious
                }
            }
        let results = try await steps(schedule, [(1000, "a"), (1250, "b")])
        #expect(results == [.recur("0", .milliseconds(250)), .recur("1", .milliseconds(500))])
        ScheduleTests.expectMetadata(observed.entries)
    }

    @Test("addDelay - provides full metadata")
    func addDelayMetadata() async throws {
        let observed = MetadataLog()
        let schedule = Schedule.spaced(by: .milliseconds(250))
            .addDelay { metadata in
                .sync {
                    observed.append(metadata)
                    return metadata.elapsedSincePrevious
                }
            }
        let results = try await steps(schedule, [(1000, "a"), (1250, "b")])
        #expect(results == [.recur("0", .milliseconds(250)), .recur("1", .milliseconds(500))])
        ScheduleTests.expectMetadata(observed.entries)
    }

    private static func expectMetadata(_ observed: [Schedule.Metadata]) {
        #expect(observed.count == 2)
        guard observed.count == 2 else { return }
        #expect(observed.map { $0.input as? String } == ["a", "b"])
        #expect(observed.map { $0.output as? Int } == [0, 1])
        #expect(observed.map(\.duration) == [.milliseconds(250), .milliseconds(250)])
        #expect(observed.map(\.attempt) == [1, 2])
        #expect(observed.map(\.start.millisecondsSinceEpoch) == [1000, 1000])
        #expect(observed.map(\.now.millisecondsSinceEpoch) == [1000, 1250])
        #expect(observed.map(\.elapsed) == [.zero, .milliseconds(250)])
        #expect(observed.map(\.elapsedSincePrevious) == [.zero, .milliseconds(250)])
    }

    @Test("concatResult - sequences self then other when collecting delays")
    func concatResultDelays() async throws {
        let left = Schedule.fixed(every: .milliseconds(500)).while { $0.attempt <= 3 }
        let schedule = left.concatResult(.fixed(every: .seconds(1)))
        let delays = try await runDelays(schedule, count: 6)
        #expect(
            delays == [
                .milliseconds(500), .milliseconds(500), .milliseconds(500),
                .seconds(1), .seconds(1), .seconds(1),
            ]
        )
    }

    @Test("concatResult - includes finite other completion when collecting delays")
    func concatResultFinite() async throws {
        let left = Schedule.fixed(every: .milliseconds(500)).while { $0.attempt <= 2 }
        let schedule = left.concatResult(.fromDelay(.seconds(1)))
        let delays = try await runDelays(schedule, count: 5)
        #expect(delays == [.milliseconds(500), .milliseconds(500), .seconds(1), .zero])
    }

    @Test("concatResult - wraps self outputs as Failure and other outputs as Success")
    func concatResultWraps() async throws {
        let schedule = Schedule.identity.upTo(times: 2).concatResult(.identity)
            .map { metadata in
                switch metadata.output as! Schedule.ConcatOutput {
                case .first(let output): "first(\(output.value))"
                case .second(let output): "second(\(output.value))"
                }
            }
        let results = try await steps(schedule, [(0, "left-1"), (0, "left-2"), (0, "right-1")])
        #expect(
            results == [
                .recur("first(left-1)", .zero), .recur("first(left-2)", .zero),
                .recur("second(right-1)", .zero),
            ]
        )
    }

    @Test("duration - recurs once after the provided duration")
    func fromDelayRecursOnce() async throws {
        #expect(try await runDelays(.fromDelay(.seconds(1)), count: 5) == [.seconds(1), .zero])
    }

    @Test("once - recurs immediately once, then completes with void")
    func onceRecursOnce() async throws {
        let results = try await steps(.once, [(0, "first"), (1000, "second")])
        #expect(results == [.recur("()", .zero), .done("()")])
    }

    @Test("once - repeats an effect exactly once after its initial execution")
    func onceRepeatsOnce() async throws {
        let executions = Mutex(0)
        _ = try await runTest(Effect.sync { executions.withLock { $0 += 1 } }.repeat(.once))
        #expect(executions.withLock { $0 } == 2)
    }

    @Test("upTo - limits by times")
    func upToTimes() async throws {
        let results = try await steps(.identity.upTo(times: 2), [(0, "a"), (0, "b"), (0, "c")])
        #expect(results == [.recur("a", .zero), .recur("b", .zero), .done("c")])
    }

    @Test("upTo - limits by duration")
    func upToDuration() async throws {
        let schedule = Schedule.identity.upTo(duration: .seconds(1))
        let results = try await steps(schedule, [(0, "a"), (1000, "b"), (1001, "c")])
        #expect(results == [.recur("a", .zero), .recur("b", .zero), .done("c")])
    }

    @Test("upTo - limits by the first exhausted option")
    func upToFirstExhausted() async throws {
        let schedule = Schedule.identity.upTo(times: 1, duration: .seconds(3600))
        #expect(
            try await steps(schedule, [(0, "a"), (0, "b")]) == [.recur("a", .zero), .done("b")]
        )
    }

    @Test("upTo - leaves the schedule unchanged when no options are specified")
    func upToNothing() async throws {
        let results = try await steps(.identity.upTo(), [(0, "a"), (0, "b")])
        #expect(results == [.recur("a", .zero), .recur("b", .zero)])
    }

    @Test("jittered - keeps delays within 80%-120% of the original")
    func jitteredBounds() async throws {
        let schedule = Schedule.spaced(by: .seconds(1)).jittered()
        let delays = try await runDelays(schedule, count: 20)
        #expect(delays.count == 20)
        #expect(delays.allSatisfy { $0 >= .milliseconds(800) && $0 <= .milliseconds(1200) })
        #expect(Set(delays).count > 1)
    }

    @Test("jittered - does not change completion output")
    func jitteredCompletion() async throws {
        let delays = try await runDelays(Schedule.fromDelay(.seconds(1)).jittered(), count: 5)
        #expect(delays.count == 2)
        #expect(delays[0] >= .milliseconds(800) && delays[0] <= .milliseconds(1200))
        #expect(delays[1] == .zero)
    }

    @Test("spaced - constant delays")
    func spacedDelays() async throws {
        let delays = try await runDelays(.spaced(by: .seconds(1)), count: 5)
        #expect(delays == Array(repeating: .seconds(1), count: 5))
    }

    @Test("fibonacci - repeats the initial delay")
    func fibonacciDelays() async throws {
        let delays = try await runDelays(.fibonacci(base: .milliseconds(100)), count: 5)
        #expect(delays == [100, 100, 200, 300, 500].map { .milliseconds($0) })
    }

    @Test("fixed - constant delays")
    func fixedDelays() async throws {
        let delays = try await runDelays(.fixed(every: .seconds(1)), count: 5)
        #expect(delays == Array(repeating: .seconds(1), count: 5))
    }

    @Test("fixed - delays until the nearest window boundary when action is slow")
    func fixedSlowAction() async throws {
        let delays = try await ScheduleTests.observedDelays(
            .fixed(every: .seconds(1)),
            action: .milliseconds(500)
        )
        #expect(delays == [1000, 500, 500, 500, 500, 0].map { .milliseconds($0) })
    }

    @Test("fixed - matches effect v3 when action duration exceeds the interval")
    func fixedOverrunningAction() async throws {
        let delays = try await ScheduleTests.observedDelays(
            .fixed(every: .seconds(1)),
            action: .milliseconds(1500)
        )
        #expect(delays == [.seconds(1), .zero, .zero, .zero, .zero, .zero])
    }

    @Test("windowed - constant delays")
    func windowedDelays() async throws {
        let delays = try await runDelays(.windowed(every: .seconds(1)), count: 5)
        #expect(delays == Array(repeating: .seconds(1), count: 5))
    }

    @Test("windowed - delays until the nearest window boundary")
    func windowedBoundary() async throws {
        let delays = try await ScheduleTests.observedDelays(
            .windowed(every: .seconds(1)),
            action: .milliseconds(1500)
        )
        #expect(delays == [1000, 500, 500, 500, 500, 0].map { .milliseconds($0) })
    }

    /// The delays `schedule`, limited to five recurrences, decides while it repeats an action
    /// lasting `action`, with a final zero.
    private static func observedDelays(_ schedule: Schedule, action: Duration) async throws
        -> [Duration]
    {
        let observed = MetadataLog()
        let limited = schedule.while { $0.attempt <= 5 }
            .tap { metadata in .sync { observed.append(metadata) } }
        let _: Any = try await runToCompletion(Effect.sleep(for: action).repeat(limited))
        return observed.entries.map(\.duration) + [.zero]
    }
}
