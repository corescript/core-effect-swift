import CoreEffect
import Foundation
import Testing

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
        let label = "fifo-thread"
        let onThread: Effect = .sync { currentThreadName() == label }
        let effect = Effect.all([
            onThread,
            onThread.forkChild().flatMap(as: Fiber.self) { $0.join },
            Effect.async { () -> Bool in currentThreadName() == label },
            Effect.yieldNow.andThen(onThread),
        ])
        let exit = await Effect.runExit(effect, executor: FIFOExecutor(label: label))
        let values = try Box(exit.value()).unbox(as: [Any].self)
        #expect(values.compactMap { $0 as? Bool } == [true, true, true, true])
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
        let onThread = await worker.run(.sync { currentThreadName() == "worker" })
        #expect(try onThread.value() as? Bool == true)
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

/// The name of the calling thread; a function, because async code cannot read `Thread.current`.
private func currentThreadName() -> String? {
    Thread.current.name
}
