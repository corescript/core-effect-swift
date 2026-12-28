import CoreEffect
import Testing

/// Ported from the partitioned cases of Effect 4.1.7 `packages/effect/test/Semaphore.test.ts`.
///
/// Upstream tasks hold their permits across `TestClock` sleeps and the test counts the tasks
/// that ran by each instant. Here each task holds its permits until its own deferred opens, and
/// the test counts the tasks holding permits at each step.
@Suite("Semaphore.Partitioned partitions")
struct PartitionedSemaphorePartitionTests {
    /// Tasks that each record their key when they acquire permits, then hold them until released.
    private final class Tasks: Sendable {
        let semaphore: Semaphore.Partitioned
        let log = Log()
        private let gates = Ref([Deferred]())

        init(permits: Int) {
            semaphore = Semaphore.Partitioned(permits: permits)
        }

        /// Starts a task taking `permits` permits for `key`; it records `label` once it holds
        /// them.
        func start(_ label: String, _ permits: Int, key: String) async throws -> Fiber {
            let gate = Deferred()
            _ = try await run(gates.update { ($0 as! [Deferred]) + [gate] })
            let body = log.record(label).andThen(gate.awaitValue)
            return try await forkImmediately(semaphore.withPermits(permits, forKey: key, body))
        }

        /// Lets the `index`th task started finish, and waits until it has.
        func finish(_ index: Int, _ fiber: Fiber) async {
            (gates.getSync() as! [Deferred])[index].open()
            _ = await fiber.awaitExit()
        }
    }

    @Test("basic single partition operation")
    func singlePartition() async throws {
        let tasks = Tasks(permits: 4)
        let fibers = try await (0..<4).asyncMap { try await tasks.start("\($0)", 2, key: "p1") }
        #expect(tasks.log.entries.count == 2)
        await tasks.finish(0, fibers[0])
        await tasks.finish(1, fibers[1])
        await tasks.finish(2, fibers[2])
        await tasks.finish(3, fibers[3])
        #expect(tasks.log.entries.count == 4)
    }

    @Test("multiple partitions share total permits")
    func partitionsSharePermits() async throws {
        let tasks = Tasks(permits: 4)
        let first = try await tasks.start("p1-task1", 2, key: "p1")
        let second = try await tasks.start("p2-task1", 2, key: "p2")
        let third = try await tasks.start("p1-task2", 2, key: "p1")
        #expect(tasks.log.entries == ["p1-task1", "p2-task1"])
        await tasks.finish(0, first)
        await tasks.finish(2, third)
        await tasks.finish(1, second)
        #expect(tasks.log.entries.count == 3)
    }

    @Test("round-robin fairness across partitions")
    func roundRobin() async throws {
        let semaphore = Semaphore.Partitioned(permits: 2)
        let log = Log()
        let gate = Deferred()
        let immediately = ForkOptions(startsImmediately: true)
        let initial = log.record("p1-initial").andThen(gate.awaitValue)
        let tasks = ["p1-task1", "p1-task2", "p1-task3", "p2-task1", "p2-task2", "p2-task3"]
        let forks =
            [semaphore.withPermits(2, forKey: "p1", initial)]
            + tasks.map { label in
                semaphore.withPermits(1, forKey: String(label.prefix(2)), log.record(label))
            }
        let program = Effect.all(forks.map { $0.forkChild(options: immediately) }).flatMap {
            fibers in
            let fibers = try Box(fibers).unbox(as: [Any].self).map {
                try Box($0).unbox(as: Fiber.self)
            }
            // Yielding lets every forked task reach its wait on the executor before the holder
            // releases, so the tasks resume in the order the permits are granted.
            return Effect.yieldNow.andThen(gate.succeed(())).andThen(Fiber.awaitAll(fibers))
        }
        _ = try await Effect.run(program, executor: FIFOExecutor(label: "round-robin"))
        #expect(
            log.entries == [
                "p1-initial", "p1-task1", "p2-task1", "p1-task2", "p2-task2", "p1-task3",
                "p2-task3",
            ]
        )
    }

    @Test("requesting more permits than total returns never")
    func moreThanTotalNeverCompletes() async throws {
        let semaphore = Semaphore.Partitioned(permits: 4)
        let fiber = try await forkImmediately(semaphore.withPermits(5, forKey: "p1", .succeed(42)))
        #expect(fiber.poll() == nil)
        #expect(try await value(semaphore.available, as: Int.self) == 4)
        _ = try await run(fiber.interrupt)
    }

    @Test("different permit sizes on same partition")
    func differentSizesSamePartition() async throws {
        let tasks = Tasks(permits: 5)
        let fibers = [
            try await tasks.start("large", 3, key: "p1"),
            try await tasks.start("small-1", 1, key: "p1"),
            try await tasks.start("small-2", 1, key: "p1"),
        ]
        #expect(tasks.log.entries == ["large", "small-1", "small-2"])
        for (index, fiber) in fibers.enumerated() { await tasks.finish(index, fiber) }
    }

    @Test("interruption releases permits")
    func interruptionReleasesPermits() async throws {
        let semaphore = Semaphore.Partitioned(permits: 2)
        let log = Log()
        let fiber = try await forkImmediately(
            semaphore.withPermits(2, forKey: "p1", Effect.never.andThen(log.record("long-task")))
        )
        _ = try await run(fiber.interrupt)
        _ = try await run(semaphore.withPermits(2, forKey: "p1", log.record("after-interrupt")))
        #expect(log.entries == ["after-interrupt"])
    }

    @Test("interruption with partial permit acquisition releases all taken permits")
    func partialAcquisitionInterrupted() async throws {
        let tasks = Tasks(permits: 3)
        let first = try await tasks.start("first", 2, key: "p1")
        let second = try await tasks.start("second", 3, key: "p2")
        _ = try await run(second.interrupt)
        _ = try await run(
            tasks.semaphore.withPermits(1, forKey: "p3", tasks.log.record("can-acquire-one"))
        )
        #expect(tasks.log.entries == ["first", "can-acquire-one"])
        await tasks.finish(0, first)
        _ = try await run(
            tasks.semaphore.withPermits(3, forKey: "p4", tasks.log.record("all-three"))
        )
        #expect(tasks.log.entries == ["first", "can-acquire-one", "all-three"])
    }

    @Test("exact permit match")
    func exactPermitMatch() async throws {
        let tasks = Tasks(permits: 4)
        let exact = try await tasks.start("exact-match", 4, key: "p1")
        let waiting = try await tasks.start("waiting", 1, key: "p2")
        #expect(tasks.log.entries == ["exact-match"])
        await tasks.finish(0, exact)
        await tasks.finish(1, waiting)
        #expect(tasks.log.entries == ["exact-match", "waiting"])
    }

    @Test("many partitions")
    func manyPartitions() async throws {
        let tasks = Tasks(permits: 3)
        let fibers = try await (0..<10).asyncMap { index in
            try await tasks.start("p\(index % 5)-task", 1, key: "partition-\(index % 5)")
        }
        #expect(tasks.log.entries.count == 3)
        for (index, fiber) in fibers.enumerated() { await tasks.finish(index, fiber) }
        #expect(tasks.log.entries.count == 10)
    }

    @Test("partial permit allocation")
    func partialAllocation() async throws {
        let tasks = Tasks(permits: 3)
        let first = try await tasks.start("first", 2, key: "p1")
        let second = try await tasks.start("second", 2, key: "p2")
        #expect(second.poll() == nil)
        #expect(tasks.log.entries == ["first"])
        await tasks.finish(0, first)
        await tasks.finish(1, second)
        #expect(tasks.log.entries == ["first", "second"])
    }

    @Test("zero permits requested")
    func zeroPermitsRequested() async throws {
        let semaphore = Semaphore.Partitioned(permits: 2)
        #expect(
            try await value(semaphore.withPermits(0, forKey: "p1", .succeed(true)), as: Bool.self)
        )
    }

    @Test("sequential tasks in same partition")
    func sequentialTasks() async throws {
        let semaphore = Semaphore.Partitioned(permits: 2)
        let log = Log()
        for index in 1...3 {
            _ = try await run(semaphore.withPermits(2, forKey: "p1", log.record("task-\(index)")))
        }
        #expect(log.entries == ["task-1", "task-2", "task-3"])
    }
}
