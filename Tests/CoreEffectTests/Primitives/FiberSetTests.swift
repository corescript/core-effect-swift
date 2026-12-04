import CoreEffect
import CoreEffectTesting
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/FiberSet.test.ts`.
///
/// Not ported: "identifies FiberSet in JSON" (no JSON form in Swift), and "runtime" and
/// "makeRuntimePromise", whose `runtime` APIs CS-0001 does not include.
@Suite("FiberSet")
struct FiberSetTests {
    @Test("run registers a fiber even when it interrupts its forker during startup")
    func runRegistersDuringStartup() async throws {
        try await assertRegistersDuringStartup { work, scope in
            FiberSet.make().providingService(Scope.id, scope).flatMap(as: FiberSet.self) {
                $0.run(work, startsImmediately: true)
            }
        }
    }

    @Test("run defers startup")
    func runDefersStartup() async throws {
        let started = Ref(false)
        let program = Effect.scoped(
            FiberSet.make().flatMap(as: FiberSet.self) { set in
                set.run(started.set(true), startsImmediately: false)
            }
            .flatMap(as: Fiber.self) { fiber in
                flagAroundJoin(started, fiber)
            }
        )
        #expect(try await runTest(program) as? [Bool] == [false, true])
    }

    @Test("interrupts running fibers when the scope closes")
    func interruptsOnScopeClose() async throws {
        let interrupted = Ref(0)
        let program = Effect.scoped(
            FiberSet.make().flatMap(as: FiberSet.self) { set in
                Effect.forEachDiscarding(Array(1...10)) { _, _ in
                    set.run(Effect.never.onInterrupt { _ in interrupted.increment })
                }
                .andThen(.yieldNow)
            }
        )
        _ = try await run(program)
        #expect(interrupted.intValue == 10)
    }

    @Test("join reports the first failure without interrupting siblings or closing the set")
    func joinReportsFirstFailure() async throws {
        let scope = Scope()
        let set = try await make(FiberSet.make(), in: scope, as: FiberSet.self)
        let release = Deferred()
        let sibling = try await value(set.run(release.awaitValue), as: Fiber.self)
        _ = try await run(set.run(.fail("fail")))
        #expect(await runExit(set.join).cause?.firstError as? String == "fail")
        let next = try await value(set.run(release.succeed(())), as: Fiber.self)
        _ = try await run(next.join)
        _ = try await run(sibling.join)
        _ = try await run(scope.close(.void))
    }

    @Test("size")
    func size() async throws {
        let scope = Scope()
        let set = try await make(FiberSet.make(), in: scope, as: FiberSet.self)
        set.addSync(Effect.runFork(.never))
        set.addSync(Effect.runFork(.never))
        #expect(try await value(set.count, as: Int.self) == 2)
        _ = try await run(scope.close(.void))
        #expect(try await value(set.count, as: Int.self) == 0)
    }

    @Test("propagateInterruption false ignores external interruption")
    func externalInterruptionIgnored() async throws {
        let scope = Scope()
        let set = try await make(FiberSet.make(), in: scope, as: FiberSet.self)
        let fiber = try await value(
            set.run(.never, propagatesInterruption: false),
            as: Fiber.self
        )
        _ = try await run(fiber.interrupt)
        #expect(try await !endsAtOnce(set.join))
        _ = try await run(scope.close(.void))
    }

    @Test("propagateInterruption true fails join on external interruption")
    func externalInterruptionPropagated() async throws {
        let scope = Scope()
        let set = try await make(FiberSet.make(), in: scope, as: FiberSet.self)
        let release = Deferred()
        let fiber = try await value(
            set.run(release.awaitValue, propagatesInterruption: true).uninterruptible,
            as: Fiber.self
        )
        fiber.interruptSync(as: nil)
        release.open()
        #expect(await fiber.wasInterrupted)
        #expect(await runExit(set.join).hasInterrupts)
        _ = try await run(scope.close(.void))
    }

    @Test("awaitEmpty")
    func awaitEmpty() async throws {
        let program = Effect.scoped(
            FiberSet.make().flatMap(as: FiberSet.self) { set in
                Effect.forEachDiscarding(Array(1...4)) { _, _ in
                    set.run(.sleep(for: .seconds(1)))
                }
                .andThen(set.awaitEmpty.forkChild())
            }
            .flatMap(as: Fiber.self) { waiter in
                endsAfterAdvancing(waiter, twiceBy: .milliseconds(500))
            }
        )
        #expect(try await runTest(program) as? [Bool] == [false, true])
    }

    @Test("a fiber leaves the set when it ends, and a closed set interrupts what it is given")
    func closedSetInterruptsNewFibers() async throws {
        let scope = Scope()
        let set = try await make(FiberSet.make(), in: scope, as: FiberSet.self)
        _ = try await run(set.run(.succeed(1)))
        #expect(try await value(set.count, as: Int.self) == 0)
        _ = try await run(scope.close(.void))
        let late = Effect.runFork(.never)
        _ = try await run(set.add(late))
        #expect(await late.wasInterrupted)
        let rejected = try await value(set.run(.succeed(2)), as: Fiber.self)
        #expect(await rejected.wasInterrupted)
        #expect(await runExit(set.join).isSuccess)
    }

    @Test("clear interrupts every fiber and keeps the set open")
    func clearKeepsSetOpen() async throws {
        let scope = Scope()
        let set = try await make(FiberSet.make(), in: scope, as: FiberSet.self)
        let fibers = try await (1...3).asyncMap { _ in
            try await value(set.run(.never), as: Fiber.self)
        }
        _ = try await run(set.clear)
        for fiber in fibers { #expect(fiber.poll()?.cause?.interruptors == [-1]) }
        #expect(try await value(set.count, as: Int.self) == 0)
        #expect(try await !endsAtOnce(set.join))
        let next = try await value(set.run(.succeed(3)), as: Fiber.self)
        #expect(try await value(next.join, as: Int.self) == 3)
        _ = try await run(scope.close(.void))
    }
}
