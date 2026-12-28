import Effect
import Testing

/// An effect of a test's own type.
private struct Answer: Effectful {
    var body: Effect<Int, Never, NoRequirements> { .succeed(42) }
}

/// Typed `FiberSet`, ported from Effect 4.1.7 `packages/effect/test/FiberSet.test.ts`: the erased
/// tests cover registration, ownership and closing; these cover what the types add, the typed
/// fibers a set runs, the typed failure of ``FiberSet/join`` and the requirements `run` keeps.
///
/// Not ported: "run defers startup", whose check needs the test executor `Effect` has no typed
/// runner for yet ("a run starts at once unless asked not to" covers the typed label), and
/// "runtime", "makeRuntimePromise" and "identifies FiberSet in JSON", outside CS-0001 §4.
@Suite("FiberSet (typed)")
struct FiberSetTests {
    @Test("interrupts running fibers when the scope closes")
    func interruptsOnScopeClose() async throws {
        let interrupted = Ref(0)
        let waiting = Effect<Never, Never, NoRequirements>.never
            .onInterrupt { _ in interrupted.update { $0 + 1 } }
        let program = #scoped {
            let set = #yield(FiberSet<Never, Never>.make())
            for _ in 1...10 {
                _ = #yield(set.run(waiting))
            }
        }
        try await Effect.run(program)
        #expect(interrupted.getSync() == 10)
    }

    @Test("join reports the first failure without interrupting siblings or closing the set")
    func joinReportsFirstFailure() async throws {
        let release = Deferred<Void, Never>()
        let program: Effect<TestError?, TestError, NoRequirements> = #scoped {
            let set = #yield(FiberSet<Void, TestError>.make())
            let sibling = #yield(set.run(release.awaitValue.widenFailure(to: TestError.self)))
            _ = #yield(set.run(Effect<Void, TestError, NoRequirements>.fail(TestError("fail"))))
            let joined = #yield(set.join.exit)
            let next = #yield(set.run(release.succeed(()).asVoid.widenFailure(to: TestError.self)))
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
            let set = #yield(FiberSet<Never, Never>.make())
            set.addSync(first)
            #yield(set.add(second))
            return (set, #yield(set.count))
        }
        let (set, count) = try await Effect.run(program)
        #expect(count == 2)
        #expect(try await Effect.run(set.count) == 0)
        #expect(try await Effect.run(first.awaitExit).hasInterrupts)
        #expect(try await Effect.run(second.awaitExit).hasInterrupts)
    }

    @Test("propagateInterruption false ignores external interruption")
    func externalInterruptionIgnored() async throws {
        let program = #scoped {
            let set = #yield(FiberSet<Never, Never>.make())
            let fiber = #yield(set.run(Effect.never, propagatesInterruption: false))
            _ = #yield(fiber.interrupt)
            let joining = #yield(set.join.forkChild(options: ForkOptions(startsImmediately: true)))
            return joining.poll() == nil
        }
        #expect(try await Effect.run(program))
    }

    @Test("propagateInterruption true fails join on external interruption")
    func externalInterruptionPropagated() async throws {
        let release = Deferred<Void, Never>()
        let program = #scoped {
            let set = #yield(FiberSet<Void, Never>.make())
            let fiber = #yield(
                set.run(release.awaitValue, propagatesInterruption: true).uninterruptible
            )
            #yield(fiber.interruptFork)
            _ = #yield(release.succeed(()))
            let exit = #yield(fiber.awaitExit)
            let joined = #yield(set.join.exit)
            return exit.hasInterrupts && joined.hasInterrupts
        }
        #expect(try await Effect.run(program))
    }

    @Test("awaitEmpty")
    func awaitEmpty() async throws {
        let (first, second) = (Deferred<Void, Never>(), Deferred<Void, Never>())
        let program = #scoped {
            let set = #yield(FiberSet<Void, Never>.make())
            let firstFiber = #yield(set.run(first.awaitValue))
            _ = #yield(set.run(second.awaitValue))
            let waiter = #yield(
                set.awaitEmpty.forkChild(options: ForkOptions(startsImmediately: true))
            )
            _ = #yield(first.succeed(()))
            #yield(firstFiber.join)
            let waitedForSecond = waiter.poll() == nil
            _ = #yield(second.succeed(()))
            #yield(waiter.join)
            return waitedForSecond
        }
        #expect(try await Effect.run(program))
    }

    @Test("a run starts at once unless asked not to, and joins with its typed value")
    func startsImmediately() async throws {
        let started = Ref(false)
        let program = #scoped {
            let set = #yield(FiberSet<Int, Never>.make())
            let now = #yield(set.run(started.set(true).as(1)))
            let ranAtOnce = started.getSync()
            let later = #yield(set.run(Effect.succeed(2), startsImmediately: false))
            return (ranAtOnce, #yield(now.join) + #yield(later.join))
        }
        let (ranAtOnce, sum) = try await Effect.run(program)
        #expect(ranAtOnce)
        #expect(sum == 3)
    }

    @Test("run needs what its effect needs")
    func runKeepsRequirements() async throws {
        let program: Effect<Int, Never, any ProvidesStep> = #scoped {
            let set = #yield(FiberSet<Int, Never>.make())
            let fiber = #yield(set.run(Effect.step))
            return #yield(fiber.join)
        }
        #expect(try await Effect.run(program.providingService(StepService.self, 9)) == 9)
    }

    @Test("run accepts an effect of your own type")
    func runCustomEffectful() async throws {
        let program = #scoped {
            let set = #yield(FiberSet<Int, Never>.make())
            let fiber = #yield(set.run(Answer()))
            return #yield(fiber.join)
        }
        #expect(try await Effect.run(program) == 42)
    }
}
