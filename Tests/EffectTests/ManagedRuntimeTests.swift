import Effect
import Testing

/// The typed side of upstream `ManagedRuntime.test.ts` and CS-0001 §8: which effects a
/// `ManagedRuntime<Out, LayerFailure>` accepts, and how runs carry the effect's and the layer's
/// typed failures.
@Suite("ManagedRuntime", .timeLimit(.minutes(1)))
struct ManagedRuntimeTests {
    @Test("memoizes the layer build")
    func memoizesTheBuild() async throws {
        let log = Log()
        let runtime = ManagedRuntime(layer: Layer.discarding(log.record("build")))
        try await runtime.run(Effect.void)
        try await runtime.run(Effect.void)
        await runtime.dispose()
        #expect(log.entries == ["build"])
    }

    @Test("provides context")
    func providesContext() async throws {
        let runtime = ManagedRuntime(layer: LiveModuleOne().asLayer())
        let one = try await runtime.run(readOne())
        await runtime.dispose()
        #expect(one == 1)
    }

    @Test("runs with a requirements proof from the main actor")
    @MainActor
    func runsWithProofFromMainActor() async throws {
        let runtime = ManagedRuntime(layer: LiveModuleOne().asLayer())
        let one = try await runtime.run(readOne()) { $0 }
        let exit = await runtime.runExit(readOne()) { $0 }
        await runtime.dispose()
        #expect(one == 1)
        #expect(exit.shape == "Success(1)")
    }

    @Test("can be built synchronously")
    func buildsSynchronously() throws {
        let runtime = ManagedRuntime(layer: LiveModuleOne().asLayer())
        let one = try runtime.runSync(readOne()) { $0 }
        #expect(one == 1)
        let exit = runtime.runSyncExit(Effect.succeed(2)) { $0 }
        #expect(exit.shape == "Success(2)")
    }

    @Test("supports await using")
    func disposeReleasesTheLayer() async throws {
        let log = Log()
        let runtime = ManagedRuntime(layer: makeLayer1(log))
        try await runtime.run(Effect.void)
        #expect(log.entries == ["Acquiring Module 1"])
        await runtime.dispose()
        #expect(log.entries == ["Acquiring Module 1", "Releasing Module 1"])
    }

    @Test("fibers are interrupted on dispose")
    func disposeInterruptsFibers() async throws {
        let runtime = ManagedRuntime(layer: Layer.empty)
        let started = Deferred<Void, Never>()
        let fiber: Fiber<Void, Never> = runtime.fork(
            started.succeed(()).andThen(Effect<Void, Never, NoRequirements>.never)
        )
        try await runtime.run(started.awaitValue)
        await runtime.dispose()
        #expect(fiber.poll()?.hasInterrupts == true)
    }

    @Test("disposeEffect inside runPromise after an async boundary releases the layer")
    func disposeEffectInsideARun() async throws {
        let log = Log()
        let runtime = ManagedRuntime(layer: makeLayer1(log))
        try await runtime.run(Effect.yield().ensuring(runtime.disposeEffect))
        #expect(log.entries == ["Acquiring Module 1", "Releasing Module 1"])
    }

    @Test("runs an effect needing a subset of the runtime's services with { $0 }")
    func runsASubset() async throws {
        let log = Log()
        let runtime = ManagedRuntime(layer: ModulesLayer.make(makeLayer1(log), makeLayer2(log)))
        let two = readTwo()
        #expect(try await runtime.run(two) { $0 } == 2)
        let exit = await runtime.runExit(two) { $0 }
        #expect(exit.shape == "Success(2)")
        let fiber = runtime.fork(two) { $0 }
        #expect(try await Effect.run(fiber.join.mapError { _ in TestError("join") }) == 2)
        await runtime.dispose()
        #expect(Set(log.entries.suffix(2)) == ["Releasing Module 1", "Releasing Module 2"])
    }

    @Test("runs an effect needing nothing on a runtime that provides services")
    func runsWithoutRequirements() async throws {
        let runtime = ManagedRuntime(layer: LiveModuleOne().asLayer())
        #expect(try await runtime.run(Effect.succeed(3)) == 3)
        let exit: Exit<Int, TestError> = await runtime.runExit(
            Effect<Int, TestError, NoRequirements>.fail(TestError("plain"))
        )
        #expect(exit.cause?.firstError == TestError("plain"))
        await runtime.dispose()
    }

    @Test("throws the effect's typed failure, or a typed CauseError, when the layer cannot fail")
    func throwsEffectFailures() async throws {
        let runtime = ManagedRuntime(layer: LiveModuleOne().asLayer())
        let failing = Effect.service(ModuleOneService.self).flatMap { _ in
            Effect<Int, TestError, NoRequirements>.fail(TestError("effect")).widen { $0 }
        }
        await #expect(throws: TestError("effect")) { try await runtime.run(failing) }
        let exit: Exit<Int, TestError> = await runtime.runExit(failing)
        #expect(exit.cause?.failures == [TestError("effect")])
        let dying = Effect<Int, TestError, NoRequirements>.die(OtherError(code: 1)).widen {
            (_: any ProvidesModuleOne) in ()
        }
        let error = await #expect(throws: CauseError<TestError>.self) {
            try await runtime.run(dying)
        }
        #expect(error?.cause.firstDefect?.value as? OtherError == OtherError(code: 1))
        await runtime.dispose()
    }

    @Test("caches the build failure for every run")
    func cachesTheBuildFailure() async throws {
        let log = Log()
        let layer = Layer<any ProvidesModuleOne, TestError, NoRequirements>.effect(
            ModuleOneService.self,
            log.record("build").andThen(
                Effect<any ModuleOne, TestError, NoRequirements>.fail(TestError("layer"))
            )
        )
        let runtime = ManagedRuntime(layer: layer)
        let one = readOne()
        await #expect(throws: TestError("layer")) { try await runtime.run(one) }
        let exit = await runtime.runExit(one) { $0 }
        #expect(exit.cause?.firstError as? TestError == TestError("layer"))
        let synchronous = runtime.runSyncExit(Effect.succeed(1)) { $0 }
        #expect(synchronous.cause?.firstError as? TestError == TestError("layer"))
        let fiber = runtime.fork(one) { $0 }
        let forked = try await Effect.run(fiber.awaitExit)
        #expect(forked.cause?.firstError as? TestError == TestError("layer"))
        #expect(log.entries == ["build"])
        await runtime.dispose()
    }

    @Test("runs a custom Effectful type")
    func runsCustomEffects() async throws {
        let runtime = ManagedRuntime(layer: LiveModuleOne().asLayer())
        #expect(try await runtime.run(ReadOne()) == 1)
        #expect(try await runtime.run(ReadOne()) { $0 } == 1)
        #expect(await runtime.runExit(ReadOne()).shape == "Success(1)")
        #expect(try runtime.runSync(ReadOne()) { $0 } == 1)
        await runtime.dispose()
    }

    @Test("cancelling the calling task interrupts the run and waits for its finalizers")
    func cancellationInterruptsTheRun() async throws {
        let log = Log()
        let started = Deferred<Void, Never>()
        let runtime = ManagedRuntime(layer: Layer.empty)
        let task = Task {
            try await runtime.run(
                started.succeed(())
                    .andThen(Effect<Void, Never, NoRequirements>.never)
                    .ensuring(log.record("finalized"))
            )
        }
        try await Effect.run(started.awaitValue)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(log.entries == ["finalized"])
        await runtime.dispose()
    }
}

/// A custom effect type that reads `ModuleOne`.
private struct ReadOne: Effectful {
    var body: Effect<Int, Never, any ProvidesModuleOne> {
        readOne()
    }
}
