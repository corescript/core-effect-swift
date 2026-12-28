import CoreEffect
import CoreEffectTesting
import Synchronization
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/FiberHandle.test.ts`.
///
/// Not ported: "runtime", "runtime onlyIfMissing" and "makeRuntimePromise", whose `runtime`
/// APIs CS-0001 does not include. "retains ownership of a replacement made by a synchronous
/// finalizer" registers its third fiber as `runtime` does, with `Effect.runFork` and `setSync`,
/// and waits for the replaced fiber's finalizer, which runs on that fiber's own task here.
@Suite("FiberHandle")
struct FiberHandleTests {
    @Test("run registers a fiber even when it interrupts its forker during startup")
    func runRegistersDuringStartup() async throws {
        try await assertRegistersDuringStartup { work, scope in
            FiberHandle.make().providingService(Scope.id, scope).flatMap(as: FiberHandle.self) {
                $0.run(startsImmediately: true, effect: work)
            }
        }
    }

    @Test("closing the scope waits for asynchronous cleanup of a replaced fiber")
    func closeWaitsForReplacedFiber() async throws {
        let log = Log()
        let (started, release) = (Deferred(), Deferred())
        let scope = Scope()
        _ = try await run(scope.addFinalizer(log.record("resource released")))
        let handle = try await make(FiberHandle.make(), in: scope, as: FiberHandle.self)
        let worker = started.succeed(()).andThen(.never).onInterrupt { _ in
            release.awaitValue.andThen(log.record("worker cleanup done"))
        }
        let previous = try await value(handle.run(effect: worker), as: Fiber.self)
        _ = try await run(started.awaitValue)
        _ = try await run(handle.run(effect: .never))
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
            FiberHandle.make().flatMap(as: FiberHandle.self) { handle in
                handle.run(startsImmediately: false, effect: started.set(true))
            }
            .flatMap(as: Fiber.self) { fiber in
                flagAroundJoin(started, fiber)
            }
        )
        #expect(try await runTest(program) as? [Bool] == [false, true])
    }

    @Test("interrupts the current fiber when the scope closes")
    func interruptsOnScopeClose() async throws {
        let interrupted = Ref(0)
        let program = Effect.scoped(
            FiberHandle.make().flatMap(as: FiberHandle.self) { handle in
                handle.run(effect: Effect.never.onInterrupt { _ in interrupted.increment })
                    .andThen(.yieldNow)
            }
        )
        _ = try await run(program)
        #expect(interrupted.intValue == 1)
    }

    @Test("retains ownership of a replacement made by a synchronous finalizer")
    func retainsReplacementFromFinalizer() async throws {
        let scope = Scope()
        let handle = try await make(FiberHandle.make(), in: scope, as: FiberHandle.self)
        let fibers = Mutex<[Fiber]>([])
        let registerAnother = Effect.sync {
            let fiber = Effect.runFork(.never)
            handle.setSync(fiber)
            fibers.withLock { $0.append(fiber) }
            return fiber
        }
        let previous = try await value(
            handle.run(effect: Effect.never.ensuring(registerAnother)),
            as: Fiber.self
        )
        let replacement = try await value(handle.run(effect: .never), as: Fiber.self)
        _ = await previous.awaitExit()
        fibers.withLock { $0 += [previous, replacement] }
        #expect(fibers.withLock { $0.count } == 3)
        _ = try await run(scope.close(.void))
        for fiber in fibers.withLock({ $0 }) { #expect(fiber.poll() != nil) }
    }

    @Test("get and getUnsafe")
    func getFiber() async throws {
        let scope = Scope()
        let handle = try await make(FiberHandle.make(), in: scope, as: FiberHandle.self)
        #expect(unwrapped(try await run(handle.current)) == nil)
        let fiber = try await value(handle.run(effect: .never), as: Fiber.self)
        #expect(unwrapped(try await run(handle.current)) as? Fiber === fiber)
        _ = try await run(scope.close(.void))
    }

    @Test(
        "join ignores managed replacement interruptions and reports child errors without closing the handle"
    )
    func joinIgnoresReplacementInterruptions() async throws {
        let scope = Scope()
        let handle = try await make(FiberHandle.make(), in: scope, as: FiberHandle.self)
        let (release, fail) = (Deferred(), Deferred())
        let worker = try await value(
            handle.run(propagatesInterruption: true, effect: release.awaitValue).uninterruptible,
            as: Fiber.self
        )
        _ = try await run(handle.run(effect: fail.awaitValue.andThen(.fail("fail"))))
        release.open()
        #expect(await worker.wasInterrupted)
        fail.open()
        #expect(await runExit(handle.join).cause?.firstError as? String == "fail")
        let next = try await value(handle.run(effect: .succeed("next")), as: Fiber.self)
        #expect(try await value(next.join, as: String.self) == "next")
        _ = try await run(scope.close(.void))
    }

    @Test("onlyIfMissing keeps the current fiber and interrupts rejected starts")
    func onlyIfMissing() async throws {
        let scope = Scope()
        let handle = try await make(FiberHandle.make(), in: scope, as: FiberHandle.self)
        let first = try await value(handle.run(effect: .never), as: Fiber.self)
        let rejected = try await (1...2).asyncMap { _ in
            try await value(handle.run(onlyIfMissing: true, effect: .never), as: Fiber.self)
        }
        for fiber in rejected { #expect(await fiber.wasInterrupted) }
        #expect(first.poll() == nil)
        _ = try await run(scope.close(.void))
    }

    @Test("onlyIfMissing keeps the same registered fiber")
    func onlyIfMissingKeepsSameFiber() async throws {
        let scope = Scope()
        let handle = try await make(FiberHandle.make(), in: scope, as: FiberHandle.self)
        let worker = try await IdleWorker()
        handle.setSync(worker.fiber)
        handle.setSync(worker.fiber, onlyIfMissing: true)
        #expect(unwrapped(try await run(handle.current)) as? Fiber === worker.fiber)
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
        let handle = try await make(FiberHandle.make(), in: scope, as: FiberHandle.self)
        let worker = try await IdleWorker()
        handle.setSync(worker.fiber, propagatesInterruption: propagatesInterruption)
        handle.setSync(
            worker.fiber,
            onlyIfMissing: true,
            propagatesInterruption: !propagatesInterruption
        )
        _ = try await run(worker.fiber.interrupt)
        #expect(try await endsAtOnce(handle.join) == propagatesInterruption)
        _ = try await run(scope.close(.void))
    }

    @Test("clear does not remove a newer fiber installed while interrupting the previous one")
    func clearKeepsNewerFiber() async throws {
        let program = Effect.scoped(
            FiberHandle.make().flatMap(as: FiberHandle.self) { handle in
                handle.run(effect: Effect.sleep(for: .milliseconds(200)).uninterruptible)
                    .andThen(handle.clear.forkChild(options: ForkOptions(startsImmediately: true)))
                    .flatMap(as: Fiber.self) { clearing in
                        TestClock.advance(by: .milliseconds(50))
                            .andThen(handle.run(effect: .never))
                            .flatMap(as: Fiber.self) { next in
                                TestClock.advance(by: .milliseconds(200))
                                    .andThen(clearing.join)
                                    .andThen(handle.current)
                                    .map { current in
                                        [unwrapped(current) as? Fiber === next, next.poll() == nil]
                                    }
                            }
                    }
            }
        )
        #expect(try await runTest(program) as? [Bool] == [true, true])
    }

    @Test("propagateInterruption: false")
    func externalInterruptionIgnored() async throws {
        let scope = Scope()
        let handle = try await make(FiberHandle.make(), in: scope, as: FiberHandle.self)
        let fiber = try await value(
            handle.run(propagatesInterruption: false, effect: .never),
            as: Fiber.self
        )
        _ = try await run(fiber.interrupt)
        #expect(try await !endsAtOnce(handle.join))
        _ = try await run(scope.close(.void))
    }

    @Test("propagateInterruption: true")
    func externalInterruptionPropagated() async throws {
        let scope = Scope()
        let handle = try await make(FiberHandle.make(), in: scope, as: FiberHandle.self)
        let fiber = try await value(
            handle.run(propagatesInterruption: true, effect: .never),
            as: Fiber.self
        )
        _ = try await run(fiber.interrupt)
        #expect(await runExit(handle.join).hasInterrupts)
        _ = try await run(scope.close(.void))
    }

    @Test("awaitEmpty")
    func awaitEmpty() async throws {
        let program = Effect.scoped(
            FiberHandle.make().flatMap(as: FiberHandle.self) { handle in
                handle.run(effect: .sleep(for: .seconds(1)))
                    .andThen(handle.awaitEmpty.forkChild())
            }
            .flatMap(as: Fiber.self) { waiter in
                endsAfterAdvancing(waiter, twiceBy: .milliseconds(500))
            }
        )
        #expect(try await runTest(program) as? [Bool] == [false, true])
    }
}
