import CoreEffect
import Testing

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// CS-0001 verification gate 2: multi-fiber workloads on `FIFOExecutor` and `Worker` take turns
/// in exact FIFO order, as JavaScript jobs do.
@Suite("FIFO executors")
struct ExecutorTests {
    /// Three fibers that each record a step, then yield, three times, joined by their parent.
    private static func roundRobin(_ log: Log) -> Effect {
        let workers = ["a", "b", "c"].map { name in
            log.record("\(name)1").andThen(.yieldNow)
                .andThen(log.record("\(name)2")).andThen(.yieldNow)
                .andThen(log.record("\(name)3"))
        }
        return Effect.forEach(workers) { worker, _ in (worker as! Effect).forkChild() }
            .flatMap { fibers in Fiber.joinAll((fibers as! [Any]).compactMap { $0 as? Fiber }) }
    }

    private static let roundRobinOrder = ["a1", "b1", "c1", "a2", "b2", "c2", "a3", "b3", "c3"]

    @Test("fibers on a FIFOExecutor take turns in exact FIFO order")
    func fifoTurnOrder() async throws {
        let log = Log()
        let exit = await Effect.runExit(Self.roundRobin(log), executor: FIFOExecutor(label: "fifo"))
        #expect(exit.isSuccess)
        #expect(log.entries == Self.roundRobinOrder)
    }

    @Test("every fiber and async operation of a run prefers the executor's one thread")
    func runsOnTheExecutorThread() async throws {
        let thread: Effect = .sync { currentThreadID() }
        let effect = Effect.all([
            thread,
            thread.forkChild().flatMap(as: Fiber.self) { $0.join },
            Effect.async { currentThreadID() },
            Effect.yieldNow.andThen(thread),
        ])
        let exit = await Effect.runExit(effect, executor: FIFOExecutor(label: "fifo-thread"))
        let threads = try Box(exit.value()).unbox(as: [Any].self).compactMap { $0 as? UInt }
        #expect(threads.count == 4)
        #expect(Set(threads).count == 1)
    }

    @Test("fibers resumed by callbacks continue in the order they were resumed")
    func resumptionOrder() async throws {
        let log = Log()
        let gates = (0..<3).map { _ in Deferred() }
        let waiters = gates.enumerated().map { index, gate in
            gate.awaitValue.andThen(log.record("resumed \(index)"))
        }
        let effect = Effect.forEach(waiters) { waiter, _ in (waiter as! Effect).forkChild() }
            .flatMap { fibers in
                let fibers = (fibers as! [Any]).compactMap { $0 as? Fiber }
                return Effect.yieldNow
                    .andThen(gates[2].succeed(())).andThen(gates[0].succeed(()))
                    .andThen(gates[1].succeed(()))
                    .andThen(Fiber.joinAll(fibers))
            }
        _ = await Effect.runExit(effect, executor: FIFOExecutor(label: "resumptions"))
        #expect(log.entries == ["resumed 2", "resumed 0", "resumed 1"])
    }

    @Test("a Worker runs its fibers on its own thread in exact FIFO order")
    func workerTurnOrder() async throws {
        let worker = Worker(label: "worker")
        let log = Log()
        let exit = await worker.run(Self.roundRobin(log))
        #expect(exit.isSuccess)
        #expect(log.entries == Self.roundRobinOrder)
        let thread: Effect = .sync { currentThreadID() }
        let first = try await worker.run(thread).value() as? UInt
        let second = try await worker.run(Effect.yieldNow.andThen(thread)).value() as? UInt
        let elsewhere = try await Worker(label: "other").run(thread).value() as? UInt
        #expect(first != nil)
        #expect(first == second)
        #expect(first != elsewhere)
        #expect(worker.label == "worker")
    }

    @Test("a Worker's actor methods share its executor with the fibers it runs")
    func workerIsolation() async {
        let worker = Worker(label: "isolated")
        let exits = await withTaskGroup(of: Exit.self) { group in
            for index in 0..<5 {
                group.addTask { await worker.run(.succeed(index)) }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
        #expect(exits.allSatisfy { $0.isSuccess })
        let values = exits.compactMap { exit in (try? exit.value()) as? Int }
        #expect(Set(values) == [0, 1, 2, 3, 4])
    }
}

/// An identifier of the calling thread.
private func currentThreadID() -> UInt {
    #if canImport(Darwin)
        UInt(bitPattern: pthread_self())
    #else
        UInt(pthread_self())
    #endif
}
