import CoreEffect
import CoreEffectTesting
import Synchronization
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/FiberMap.test.ts`.
///
/// Not ported: "runtime", "runtime onlyIfMissing" and "makeRuntimePromise", whose `runtime`
/// APIs CS-0001 does not include. "retains ownership of replacements made by a synchronous
/// finalizer" registers its third fiber as `runtime` does, with `Effect.runFork` and `setSync`;
/// interrupting a fiber resumes it on its own task here, so the port waits for the replaced
/// fiber's finalizer instead of observing it synchronously.
@Suite("FiberMap")
struct FiberMapTests {
    @Test("run registers a fiber even when it interrupts its forker during startup")
    func runRegistersDuringStartup() async throws {
        try await assertRegistersDuringStartup { work, scope in
            FiberMap.make().providingService(Scope.id, scope).flatMap(as: FiberMap.self) {
                $0.run(forKey: "key", startsImmediately: true, effect: work)
            }
        }
    }

    @Test("closing the scope waits for asynchronous cleanup of a replaced fiber")
    func closeWaitsForReplacedFiber() async throws {
        let log = Log()
        let (started, release) = (Deferred(), Deferred())
        let scope = Scope()
        _ = try await run(scope.addFinalizer(log.record("resource released")))
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let worker = started.succeed(()).andThen(.never).onInterrupt { _ in
            release.awaitValue.andThen(log.record("worker cleanup done"))
        }
        let previous = try await value(map.run(forKey: "key", effect: worker), as: Fiber.self)
        _ = try await run(started.awaitValue)
        _ = try await run(map.run(forKey: "key", effect: .never))
        let closing = try await forkImmediately(scope.close(.void))
        release.open()
        _ = try await run(closing.join)
        _ = await previous.awaitExit()
        #expect(log.entries == ["worker cleanup done", "resource released"])
    }

    @Test("run defers startup")
    func runDefersStartup() async throws {
        let started = Ref(false)
        let program = Effect.scoped(
            FiberMap.make().flatMap(as: FiberMap.self) { map in
                map.run(forKey: "key", startsImmediately: false, effect: started.set(true))
            }
            .flatMap(as: Fiber.self) { fiber in
                flagAroundJoin(started, fiber)
            }
        )
        #expect(try await runTest(program) as? [Bool] == [false, true])
    }

    @Test("retains ownership of replacements made by a synchronous finalizer")
    func retainsReplacementsFromFinalizer() async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let fibers = Mutex<[Fiber]>([])
        let registerAnother = Effect.sync {
            let fiber = Effect.runFork(.never)
            map.setSync(fiber, forKey: "key")
            fibers.withLock { $0.append(fiber) }
            return fiber
        }
        let previous = try await value(
            map.run(forKey: "key", effect: Effect.never.ensuring(registerAnother)),
            as: Fiber.self
        )
        let replacement = try await value(map.run(forKey: "key", effect: .never), as: Fiber.self)
        _ = await previous.awaitExit()
        fibers.withLock { $0 += [previous, replacement] }
        #expect(fibers.withLock { $0.count } == 3)
        _ = try await run(scope.close(.void))
        for fiber in fibers.withLock({ $0 }) { #expect(fiber.poll() != nil) }
    }

    @Test("removes a synchronously completed replacement")
    func removesCompletedReplacement() async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let previous = try await value(map.run(forKey: "key", effect: .never), as: Fiber.self)
        let replacement = try await value(
            map.run(forKey: "key", effect: .succeed("done")),
            as: Fiber.self
        )
        #expect(try await value(replacement.join, as: String.self) == "done")
        #expect(await previous.wasInterrupted)
        #expect(try await value(map.count, as: Int.self) == 0)
        _ = try await run(scope.close(.void))
    }

    @Test("interrupts fibers")
    func interruptsFibers() async throws {
        let interrupted = Ref(0)
        let program = Effect.scoped(
            FiberMap.make().flatMap(as: FiberMap.self) { map in
                Effect.forEachDiscarding(Array(1...10)) { key, _ in
                    map.run(
                        forKey: try Box(key).unbox(as: Int.self),
                        effect: Effect.never.onInterrupt { _ in interrupted.increment }
                    )
                }
                .andThen(.yieldNow)
            }
        )
        _ = try await run(program)
        #expect(interrupted.intValue == 10)
    }

    @Test("get and getUnsafe")
    func getFiber() async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        #expect(unwrapped(try await run(map.fiber(forKey: "a"))) == nil)
        let fiber = try await value(map.run(forKey: "a", effect: .never), as: Fiber.self)
        #expect(unwrapped(try await run(map.fiber(forKey: "a"))) as? Fiber === fiber)
        #expect(try await value(map.contains(key: "a"), as: Bool.self))
        _ = try await run(scope.close(.void))
    }

    @Test("join reports the first failure without interrupting siblings or closing the map")
    func joinReportsFirstFailure() async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let release = Deferred()
        let sibling = try await value(
            map.run(forKey: "a", effect: release.awaitValue),
            as: Fiber.self
        )
        _ = try await run(map.run(forKey: "b", effect: .fail("fail")))
        _ = try await run(map.run(forKey: "c", effect: .fail("ignored")))
        #expect(await runExit(map.join).cause?.firstError as? String == "fail")
        let next = try await value(
            map.run(forKey: "d", effect: release.succeed(())),
            as: Fiber.self
        )
        _ = try await run(next.join)
        _ = try await run(sibling.join)
        _ = try await run(scope.close(.void))
    }

    @Test("size")
    func size() async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        map.setSync(Effect.runFork(.never), forKey: "a")
        map.setSync(Effect.runFork(.never), forKey: "b")
        #expect(try await value(map.count, as: Int.self) == 2)
        _ = try await run(scope.close(.void))
        #expect(try await value(map.count, as: Int.self) == 0)
    }

    @Test("onlyIfMissing")
    func onlyIfMissing() async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let first = try await value(map.run(forKey: "a", effect: .never), as: Fiber.self)
        let rejected = try await (1...2).asyncMap { _ in
            try await value(
                map.run(forKey: "a", onlyIfMissing: true, effect: .never),
                as: Fiber.self
            )
        }
        for fiber in rejected { #expect(await fiber.wasInterrupted) }
        #expect(first.poll() == nil)
        _ = try await run(scope.close(.void))
    }

    @Test("onlyIfMissing keeps the same registered fiber")
    func onlyIfMissingKeepsSameFiber() async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let worker = try await IdleWorker()
        map.setSync(worker.fiber, forKey: "key")
        map.setSync(worker.fiber, forKey: "key", onlyIfMissing: true)
        #expect(unwrapped(try await run(map.fiber(forKey: "key"))) as? Fiber === worker.fiber)
        #expect(worker.fiber.poll() == nil)
        #expect(worker.cleanups.intValue == 0)
        _ = try await run(scope.close(.void))
    }

    @Test(
        "same-fiber registration preserves propagateInterruption",
        arguments: [false, true]
    )
    func sameFiberKeepsPropagation(propagatesInterruption: Bool) async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let worker = try await IdleWorker()
        map.setSync(worker.fiber, forKey: "key", propagatesInterruption: propagatesInterruption)
        map.setSync(
            worker.fiber,
            forKey: "key",
            onlyIfMissing: true,
            propagatesInterruption: !propagatesInterruption
        )
        _ = try await run(worker.fiber.interrupt)
        #expect(try await endsAtOnce(map.join) == propagatesInterruption)
        _ = try await run(scope.close(.void))
    }

    @Test("propagateInterruption false")
    func externalInterruptionIgnored() async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let fiber = try await value(
            map.run(forKey: "a", propagatesInterruption: false, effect: .never),
            as: Fiber.self
        )
        _ = try await run(fiber.interrupt)
        #expect(try await !endsAtOnce(map.join))
        _ = try await run(scope.close(.void))
    }

    @Test("propagateInterruption true")
    func externalInterruptionPropagated() async throws {
        let scope = Scope()
        let map = try await make(FiberMap.make(), in: scope, as: FiberMap.self)
        let release = Deferred()
        let fiber = try await value(
            map.run(forKey: "a", propagatesInterruption: true, effect: release.awaitValue)
                .uninterruptible,
            as: Fiber.self
        )
        fiber.interruptSync(as: nil)
        release.open()
        #expect(await fiber.wasInterrupted)
        #expect(await runExit(map.join).hasInterrupts)
        _ = try await run(scope.close(.void))
    }

    @Test("awaitEmpty")
    func awaitEmpty() async throws {
        let program = Effect.scoped(
            FiberMap.make().flatMap(as: FiberMap.self) { map in
                Effect.forEachDiscarding(["a", "b", "c", "d"]) { key, _ in
                    map.run(
                        forKey: try Box(key).unbox(as: String.self),
                        effect: .sleep(for: .seconds(1))
                    )
                }
                .andThen(map.awaitEmpty.forkChild())
            }
            .flatMap(as: Fiber.self) { waiter in
                endsAfterAdvancing(waiter, twiceBy: .milliseconds(500))
            }
        )
        #expect(try await runTest(program) as? [Bool] == [false, true])
    }
}
