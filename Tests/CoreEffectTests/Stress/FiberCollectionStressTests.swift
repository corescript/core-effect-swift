import CoreEffect
import Synchronization
import Testing

/// Gate 4: fibers start, replace, remove and interrupt each other in a FiberMap from many threads
/// while its scope closes, and storms of interruptions hit many fibers at once; every resource a
/// fiber acquired must be released exactly once, and every fiber must end.
@Suite("Stress: fiber collections and interruption storms", .timeLimit(.minutes(1)))
struct FiberCollectionStressTests {
    @Test("a contended FiberMap releases every fiber it started")
    func contendedMapReleasesEveryFiber() async throws {
        let (acquired, released) = (Gauge(), Gauge())
        let job = resource(acquired, released, use: .yieldNow)
        let program = Effect.scoped(
            FiberMap.make().flatMap(as: FiberMap.self) { map in
                let workers = (0..<8).map { worker in
                    Effect.forEachDiscarding(Array(0..<500)) { _, run in
                        map.run(forKey: (worker + run) % 4, effect: job)
                    }
                }
                return .all(workers, concurrency: .unbounded)
            }
        )
        _ = try await run(program)
        #expect(acquired.value > 0)
        #expect(acquired.value == released.value)
    }

    @Test("concurrent onlyIfMissing runs start one fiber per key")
    func onlyIfMissingStartsOneFiberPerKey() async throws {
        for _ in 0..<100 {
            let started = Gauge()
            let job = started.adding().andThen(.never)
            let program = Effect.scoped(
                FiberMap.make().flatMap(as: FiberMap.self) { map in
                    let callers = (0..<64).map { caller in
                        map.run(forKey: caller % 2, onlyIfMissing: true, effect: job)
                    }
                    return Effect.all(callers, concurrency: .unbounded).andThen(map.count)
                }
            )
            #expect(try await value(program, as: Int.self) == 2)
            #expect(started.value == 2)
        }
    }

    @Test("replacements, removals and clears racing the scope's close end every fiber once")
    func mapOperationsRacingClose() async throws {
        let (acquired, released) = (Gauge(), Gauge())
        let job = resource(acquired, released, use: .never)
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let started = Mutex<[Fiber]>([])
        let firstDone = Deferred()
        let workers = (0..<8).map { worker in
            Effect.runFork(
                operations(on: map, seed: UInt64(worker + 1), job: job) { fiber in
                    started.withLock { $0.append(fiber) }
                }
                .ensuring(firstDone.succeed(()))
            )
        }
        let closing = Effect.runFork(firstDone.awaitValue.andThen(scope.close(.void)))
        for exit in await exits(of: workers) {
            #expect(exit.isSuccess || exit.cause?.hasInterruptsOnly == true)
        }
        #expect(await closing.awaitExit().isSuccess)
        #expect(started.withLock { $0 }.allSatisfy { $0.poll() != nil })
        #expect(acquired.value == released.value)
        #expect(try await value(map.count, as: Int.self) == 0)
    }

    @Test("interrupting many fibers at once releases each resource exactly once")
    func interruptionStormReleasesOnce() async throws {
        let count = 2000
        let (acquired, released) = (Gauge(), Gauge())
        let allAcquired = Deferred()
        let acquire = Effect.sync { acquired.add() }.flatMap(as: Int.self) { total in
            total == count ? allAcquired.succeed(()) : .void
        }
        let fibers = (0..<count).map { _ in
            Effect.runFork(
                .acquireUseRelease(
                    acquire: acquire,
                    release: { _, _ in released.adding() },
                    use: { _ in .never }
                )
            )
        }
        _ = try await run(allAcquired.awaitValue)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                group.addTask { for fiber in fibers { fiber.interruptSync(as: nil) } }
            }
        }
        for exit in await exits(of: fibers) { #expect(exit.cause?.hasInterruptsOnly == true) }
        #expect(released.value == count)
    }
}

/// An effect that acquires a resource, uses it with `use` and releases it, counting both.
private func resource(_ acquired: Gauge, _ released: Gauge, use: Effect) -> Effect {
    .acquireUseRelease(
        acquire: acquired.adding(),
        release: { _, _ in released.adding() },
        use: { _ in use }
    )
}

/// A worker's mix of runs, removals and clears on `map`, drawn from `seed`; `record` receives
/// every fiber a run starts.
private func operations(
    on map: FiberMap,
    seed: UInt64,
    job: Effect,
    record: @escaping @Sendable (Fiber) -> Void
) -> Effect {
    var shuffle = Shuffle(seed: seed)
    let steps = (0..<150).map { _ -> Effect in
        let key = shuffle.below(6)
        switch shuffle.below(8) {
        case 0: return map.remove(forKey: key)
        case 1: return map.clear
        default: return map.run(forKey: key, effect: job).map(as: Fiber.self) { record($0) }
        }
    }
    return .forEachDiscarding(steps) { step, _ in try Box(step).unbox(as: Effect.self) }
}
