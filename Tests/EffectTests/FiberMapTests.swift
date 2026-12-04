import Effect
import Testing

/// Typed `FiberMap`, ported from Effect 4.1.7 `packages/effect/test/FiberMap.test.ts`: the erased
/// tests cover replacement, ownership and closing; these cover what the types add, the key type,
/// the typed fibers a map holds, the typed failure of ``FiberMap/join`` and the requirements
/// `run` keeps.
///
/// Not ported: the startup, replacement and finalizer races, which have nothing typed to add,
/// "run defers startup", whose check needs the test executor, and "runtime", "runtime
/// onlyIfMissing" and "makeRuntimePromise", outside CS-0001 §4.
@Suite("FiberMap (typed)")
struct FiberMapTests {
    @Test("interrupts fibers")
    func interruptsFibers() async throws {
        let interrupted = Ref(0)
        let waiting = Effect<Never, Never, NoRequirements>.never
            .onInterrupt { _ in interrupted.update { $0 + 1 } }
        let program = #scoped {
            let map = #yield(FiberMap<Int, Never, Never>.make())
            for key in 1...10 {
                _ = #yield(map.run(forKey: key, effect: waiting))
            }
        }
        try await Effect.run(program)
        #expect(interrupted.getSync() == 10)
    }

    @Test("get and getUnsafe")
    func fiberForKey() async throws {
        let program = #scoped {
            let map = #yield(FiberMap<String, String, Never>.make())
            let before = #yield(map.fiber(forKey: "a"))
            let fiber = #yield(
                map.run(forKey: "a", effect: Effect<String, Never, NoRequirements>.never)
            )
            let after = #yield(map.fiber(forKey: "a"))
            let contains = #yield(map.contains(key: "a"))
            return (before == nil, after?.id == fiber.id, contains)
        }
        let (emptyBefore, sameFiber, contains) = try await Effect.run(program)
        #expect(emptyBefore)
        #expect(sameFiber)
        #expect(contains)
    }

    @Test("join reports the first failure without interrupting siblings or closing the map")
    func joinReportsFirstFailure() async throws {
        let release = Deferred<Void, Never>()
        let program: Effect<TestError?, TestError, NoRequirements> = #scoped {
            let map = #yield(FiberMap<String, Void, TestError>.make())
            let sibling = #yield(
                map.run(forKey: "a", effect: release.awaitValue.widenFailure(to: TestError.self))
            )
            _ = #yield(
                map.run(
                    forKey: "b",
                    effect: Effect<Void, TestError, NoRequirements>.fail(TestError("fail"))
                )
            )
            _ = #yield(
                map.run(
                    forKey: "c",
                    effect: Effect<Void, TestError, NoRequirements>.fail(TestError("ignored"))
                )
            )
            let joined = #yield(map.join.exit)
            let next = #yield(
                map.run(
                    forKey: "d",
                    effect: release.succeed(()).asVoid.widenFailure(to: TestError.self)
                )
            )
            #yield(next.join)
            #yield(sibling.join)
            return joined.cause?.firstError
        }
        #expect(try await Effect.run(program) == TestError("fail"))
    }

    @Test("size")
    func size() async throws {
        let first = Effect.fork(Effect<Never, Never, NoRequirements>.never)
        let second = Effect.fork(Effect<Never, Never, NoRequirements>.never)
        let program = #scoped {
            let map = #yield(FiberMap<String, Never, Never>.make())
            map.setSync(first, forKey: "a")
            #yield(map.set(second, forKey: "b"))
            return (map, #yield(map.count))
        }
        let (map, count) = try await Effect.run(program)
        #expect(count == 2)
        #expect(try await Effect.run(map.count) == 0)
        #expect(try await Effect.run(second.awaitExit).hasInterrupts)
    }

    @Test("onlyIfMissing")
    func onlyIfMissing() async throws {
        let program = #scoped {
            let map = #yield(FiberMap<String, Never, Never>.make())
            let fiberA = #yield(map.run(forKey: "a", effect: Effect.never))
            let fiberB = #yield(map.run(forKey: "a", onlyIfMissing: true, effect: Effect.never))
            let fiberC = #yield(map.run(forKey: "a", onlyIfMissing: true, effect: Effect.never))
            let exitB = #yield(fiberB.awaitExit)
            let exitC = #yield(fiberC.awaitExit)
            return exitB.hasInterrupts && exitC.hasInterrupts && fiberA.poll() == nil
        }
        #expect(try await Effect.run(program))
    }

    @Test("propagateInterruption true")
    func externalInterruptionPropagated() async throws {
        let release = Deferred<Void, Never>()
        let program = #scoped {
            let map = #yield(FiberMap<String, Void, Never>.make())
            let fiber = #yield(
                map.run(forKey: "a", propagatesInterruption: true, effect: release.awaitValue)
                    .uninterruptible
            )
            #yield(fiber.interruptFork)
            _ = #yield(release.succeed(()))
            let exit = #yield(fiber.awaitExit)
            let joined = #yield(map.join.exit)
            return exit.hasInterrupts && joined.hasInterrupts
        }
        #expect(try await Effect.run(program))
    }

    @Test("remove and clear interrupt the keyed fibers and keep the map open")
    func removeAndClear() async throws {
        let program = #scoped {
            let map = #yield(FiberMap<Int, Never, Never>.make())
            let removed = #yield(map.run(forKey: 1, effect: Effect.never))
            let cleared = #yield(map.run(forKey: 2, effect: Effect.never))
            #yield(map.remove(forKey: 1))
            let afterRemove = #yield(map.count)
            #yield(map.clear)
            let afterClear = #yield(map.count)
            let reused = #yield(map.run(forKey: 1, effect: Effect.never))
            return [
                removed.poll()?.hasInterrupts == true, cleared.poll()?.hasInterrupts == true,
                afterRemove == 1, afterClear == 0, reused.poll() == nil,
            ]
        }
        #expect(try await Effect.run(program) == [true, true, true, true, true])
    }

    @Test("awaitEmpty")
    func awaitEmpty() async throws {
        let release = Deferred<Void, Never>()
        let program = #scoped {
            let map = #yield(FiberMap<String, Void, Never>.make())
            _ = #yield(map.run(forKey: "a", effect: release.awaitValue))
            let waiter = #yield(
                map.awaitEmpty.forkChild(options: ForkOptions(startsImmediately: true))
            )
            let waited = waiter.poll() == nil
            _ = #yield(release.succeed(()))
            #yield(waiter.join)
            return waited
        }
        #expect(try await Effect.run(program))
    }

    @Test("run needs what its effect needs")
    func runKeepsRequirements() async throws {
        let program: Effect<Int, Never, any ProvidesStep> = #scoped {
            let map = #yield(FiberMap<String, Int, Never>.make())
            let fiber = #yield(map.run(forKey: "step", effect: Effect.step))
            return #yield(fiber.join)
        }
        #expect(try await Effect.run(program.providingService(StepService.self, 4)) == 4)
    }
}
