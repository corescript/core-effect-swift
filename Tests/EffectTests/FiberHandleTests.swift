import Effect
import Testing

/// Typed `FiberHandle`, ported from Effect 4.1.7 `packages/effect/test/FiberHandle.test.ts`: the
/// erased tests cover replacement, ownership and closing; these cover what the types add, the
/// typed fiber a handle holds, the typed failure of ``FiberHandle/join`` and the requirements
/// `run` keeps.
///
/// Not ported: the startup, replacement and finalizer races, which have nothing typed to add,
/// "run defers startup", whose check needs the test executor, and "runtime", "runtime
/// onlyIfMissing" and "makeRuntimePromise", outside CS-0001 §4.
@Suite("FiberHandle (typed)")
struct FiberHandleTests {
    @Test("interrupts the current fiber when the scope closes")
    func interruptsOnScopeClose() async throws {
        let interrupted = Ref(0)
        let program = #scoped {
            let handle = #yield(FiberHandle<Never, Never>.make())
            _ = #yield(
                handle.run(
                    effect: Effect<Never, Never, NoRequirements>.never
                        .onInterrupt { _ in interrupted.update { $0 + 1 } }
                )
            )
        }
        try await Effect.run(program)
        #expect(interrupted.getSync() == 1)
    }

    @Test("get and getUnsafe")
    func current() async throws {
        let program = #scoped {
            let handle = #yield(FiberHandle<String, Never>.make())
            let before = #yield(handle.current)
            let fiber = #yield(handle.run(effect: Effect<String, Never, NoRequirements>.never))
            let after = #yield(handle.current)
            return (before == nil, after?.id == fiber.id)
        }
        let (emptyBefore, sameFiber) = try await Effect.run(program)
        #expect(emptyBefore)
        #expect(sameFiber)
    }

    @Test(
        """
        join ignores managed replacement interruptions and reports child errors without closing \
        the handle
        """
    )
    func joinIgnoresReplacements() async throws {
        let (release, fail) = (Deferred<Void, Never>(), Deferred<Void, Never>())
        let program: Effect<(Bool, TestError?, String), TestError, NoRequirements> = #scoped {
            let handle = #yield(FiberHandle<String, TestError>.make())
            let worker = #yield(
                handle.run(
                    propagatesInterruption: true,
                    effect: release.awaitValue.as("worker").widenFailure(to: TestError.self)
                )
                .uninterruptible
            )
            _ = #yield(
                handle.run(
                    effect: fail.awaitValue.widenFailure(to: TestError.self)
                        .andThen(Effect<String, TestError, NoRequirements>.fail(TestError("fail")))
                )
            )
            _ = #yield(release.succeed(()))
            let workerExit = #yield(worker.awaitExit)
            _ = #yield(fail.succeed(()))
            let joined = #yield(handle.join.exit)
            let next = #yield(
                handle.run(effect: Effect<String, TestError, NoRequirements>.succeed("next"))
            )
            return (workerExit.hasInterrupts, joined.cause?.firstError, #yield(next.join))
        }
        let (workerInterrupted, failure, next) = try await Effect.run(program)
        #expect(workerInterrupted)
        #expect(failure == TestError("fail"))
        #expect(next == "next")
    }

    @Test("onlyIfMissing keeps the current fiber and interrupts rejected starts")
    func onlyIfMissing() async throws {
        let program = #scoped {
            let handle = #yield(FiberHandle<Never, Never>.make())
            let fiberA = #yield(handle.run(effect: Effect.never))
            let fiberB = #yield(handle.run(onlyIfMissing: true, effect: Effect.never))
            let fiberC = #yield(handle.run(onlyIfMissing: true, effect: Effect.never))
            let exitB = #yield(fiberB.awaitExit)
            let exitC = #yield(fiberC.awaitExit)
            return exitB.hasInterrupts && exitC.hasInterrupts && fiberA.poll() == nil
        }
        #expect(try await Effect.run(program))
    }

    @Test("propagateInterruption: true")
    func externalInterruptionPropagated() async throws {
        let program = #scoped {
            let handle = #yield(FiberHandle<Never, Never>.make())
            let fiber = #yield(handle.run(propagatesInterruption: true, effect: Effect.never))
            _ = #yield(fiber.interrupt)
            return #yield(handle.join.exit).hasInterrupts
        }
        #expect(try await Effect.run(program))
    }

    @Test("set and clear replace and interrupt the fiber in the handle")
    func setAndClear() async throws {
        let first = Effect.fork(Effect<Never, Never, NoRequirements>.never)
        let second = Effect.fork(Effect<Never, Never, NoRequirements>.never)
        let program = #scoped {
            let handle = #yield(FiberHandle<Never, Never>.make())
            handle.setSync(first)
            #yield(handle.set(second))
            let current = #yield(handle.current)
            #yield(handle.clear)
            return (current?.id == second.id, #yield(handle.current) == nil)
        }
        let (replaced, cleared) = try await Effect.run(program)
        #expect(replaced)
        #expect(cleared)
        #expect(try await Effect.run(first.awaitExit).hasInterrupts)
        #expect(try await Effect.run(second.awaitExit).hasInterrupts)
    }

    @Test("awaitEmpty")
    func awaitEmpty() async throws {
        let release = Deferred<Void, Never>()
        let program = #scoped {
            let handle = #yield(FiberHandle<Void, Never>.make())
            _ = #yield(handle.run(effect: release.awaitValue))
            let waiter = #yield(
                handle.awaitEmpty.forkChild(options: ForkOptions(startsImmediately: true))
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
            let handle = #yield(FiberHandle<Int, Never>.make())
            let fiber = #yield(handle.run(effect: Effect.step))
            return #yield(fiber.join)
        }
        #expect(try await Effect.run(program.providingService(StepService.self, 6)) == 6)
    }
}
