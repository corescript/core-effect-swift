import CoreEffect
import CoreEffectTesting
import Synchronization
import Testing

@Suite("TestExecutor")
struct TestExecutorTests {
    @Test("drainUntilQuiescent waits until every other fiber has finished or suspended")
    func drainWaitsForSettledFibers() async throws {
        let events = Events()
        let worker: @Sendable (String) -> Effect = { label in
            Effect.yieldNow.andThen(.yieldNow).andThen(events.record(label))
                .andThen(Effect.never)
                .forkChild()
        }
        let program = worker("a").then { worker("b") }
            .then { TestExecutorTests.currentExecutor }
            .flatMap(as: TestExecutor.self) { executor in
                executor.drainUntilQuiescent().map { _ in events.entries }
            }
        #expect(try await testValue(program, as: [String].self) == ["a", "b"])
    }

    @Test("fibers suspended on an external waiter count as settled")
    func externalWaitersAreQuiescent() async throws {
        let deferred = Deferred()
        let program = deferred.awaitValue.forkChild()
            .flatMap(as: Fiber.self) { waiter in
                TestExecutorTests.currentExecutor
                    .flatMap(as: TestExecutor.self) { $0.drainUntilQuiescent() }
                    .map { _ in waiter.poll() == nil }
            }
        #expect(try await testValue(program, as: Bool.self))
    }

    @Test("jobs run one at a time in the order they were enqueued")
    func jobsRunInFIFOOrder() async throws {
        let events = Events()
        let turn: @Sendable (String) -> Effect = { label in
            events.record("\(label)1").andThen(.yieldNow).andThen(events.record("\(label)2"))
        }
        _ = try await runTest(
            Effect.all([turn("a"), turn("b"), turn("c")], concurrency: .unbounded)
        )
        #expect(events.entries == ["a1", "b1", "c1", "a2", "b2", "c2"])
    }

    @Test("a drain gives up with a defect when fibers never settle")
    func drainGivesUp() async throws {
        let program = Effect.yieldNow.repeat(.forever).forkChild()
            .then { TestExecutorTests.currentExecutor }
            .flatMap(as: TestExecutor.self) { $0.drainUntilQuiescent() }
        let exit = await TestRuntime().runExit(program)
        let defect = exit.cause?.firstDefect as? NonQuiescentDefect
        #expect(defect == NonQuiescentDefect(jobs: 100_000))
        #expect(defect?.description.contains("never became quiescent") == true)
    }

    @Test("a Swift task running an async operation under the runtime uses its executor")
    func asyncOperationsRunOnTheExecutor() async throws {
        let program = TestExecutorTests.currentExecutor
            .flatMap(as: TestExecutor.self) { executor in
                Effect.async { () async -> Any in
                    await Task.yield()
                    return true
                }
                .map { _ in executor.isQuiescent }
            }
        #expect(try await testValue(program, as: Bool.self) == false)
    }

    static var currentExecutor: Effect {
        Effect.reference(References.scheduler).map { ($0 as! Scheduler).executor as Any }
            .map { $0 as! TestExecutor }
    }
}

@Suite("TestRuntime")
struct TestRuntimeTests {
    @Test("runTest returns the value of a successful effect")
    func runTestReturnsValue() async throws {
        #expect(try await testValue(.succeed(42), as: Int.self) == 42)
    }

    @Test("runTest throws the failure of a failed effect")
    func runTestThrows() async {
        await #expect(throws: Cause.self) { _ = try await runTest(.fail("boom")) }
        let exit = await runTestExit(.fail("boom"))
        #expect(exit.cause?.firstError as? String == "boom")
    }

    @Test("each runtime starts its clock at the epoch")
    func clockStartsAtEpoch() async throws {
        #expect(try await testValue(.currentTime, as: Instant.self) == .epoch)
        let later = TestRuntime(initialTime: Instant(millisecondsSinceEpoch: 5000))
        #expect(try await later.run(.currentTimeMilliseconds) as? Int == 5000)
    }

    @Test("the runtime's context installs its clock, random, logger and scheduler")
    func contextInstallsServices() async throws {
        let runtime = TestRuntime()
        let program = Effect.all([
            Effect.clock, Effect.random, Effect.reference(References.logger),
            Effect.reference(References.minimumLogLevel),
        ])
        let values = try await runtime.run(program) as! [Any]
        #expect(values[0] as? TestClock === runtime.clock)
        #expect(values[1] as? TestRandom === runtime.random)
        #expect(values[2] as? TestLogger === runtime.logger)
        #expect(values[3] as? LogLevel == .all)
    }
}
