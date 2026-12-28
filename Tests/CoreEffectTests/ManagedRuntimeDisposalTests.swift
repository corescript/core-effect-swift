import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/ManagedRuntime.test.ts`: disposal from inside.
///
/// Disposal runs from the runtime's own fibers, layers and finalizers here, and must neither
/// deadlock nor release the layer before the runtime's fibers have finished. Effect's
/// `Effect.sleep(1)` async boundaries are `Effect.yieldNow` here, and its 500 ms deadlock bounds
/// are the suite's time limit.
@Suite("ManagedRuntime disposal", .timeLimit(.minutes(1)))
struct ManagedRuntimeDisposalTests {
    typealias Fixtures = LayerFixtures

    @Test("disposeEffect inside runPromise after an async boundary releases the layer")
    func disposeInsideARun() async throws {
        let released = Fixtures.Counter()
        let runtime = ManagedRuntime(layer: Self.releasing(released))
        _ = try await runtime.run(Effect.yieldNow.ensuring(runtime.disposeEffect))
        #expect(released.value == 1)
    }

    @Test("disposeEffect inside an immediately started request child releases the layer")
    func disposeInsideARequestChild() async throws {
        let released = Fixtures.Counter()
        let runtime = ManagedRuntime(layer: Self.releasing(released))
        let child = runtime.disposeEffect.forkChild(options: ForkOptions(startsImmediately: true))
        _ = try await runtime.run(
            Effect.yieldNow.andThen(child).flatMap(as: Fiber.self) { $0.join }
        )
        #expect(released.value == 1)
    }

    @Test("a request that disposes the runtime before its first async step keeps running")
    func disposingRequestKeepsRunning() async throws {
        let released = Fixtures.Counter()
        let layer = Layer.discarding(
            .addFinalizer { _ in Effect.yieldNow.andThen(.sync { released.increment() }) }
        )
        let runtime = ManagedRuntime(layer: layer)
        _ = try await runtime.run(.void)
        let result = try await runtime.run(
            runtime.disposeEffect.andThen(.yieldNow).as("finished")
        )
        #expect(result as? String == "finished")
        #expect(released.value == 1)
    }

    @Test("a layer build that disposes the runtime is interrupted")
    func buildThatDisposesIsInterrupted() async {
        let reference = RuntimeReference()
        let runtime = ManagedRuntime(layer: .discarding(reference.disposeEffect.andThen(.never)))
        reference.set(runtime)
        let exit = await Effect.runExit(runtime.contextEffect)
        #expect(exit.isFailure)
    }

    @Test("a layer build that disposes the runtime during a first synchronous run lets both end")
    func syncBuildThatDisposesEnds() async {
        let reference = RuntimeReference()
        let runtime = ManagedRuntime(layer: .discarding(reference.disposeEffect.andThen(.never)))
        reference.set(runtime)
        let exit = runtime.runSyncExit(.void)
        #expect(exit.isFailure)
        await runtime.dispose()
        #expect(runtime.runSyncExit(.void).cause?.firstDefect is RuntimeDisposedDefect)
    }

    @Test("detached-fiber disposal still interrupts and awaits its former request")
    func detachedDisposalAwaitsTheRequest() async throws {
        let log = Log()
        let runtime = ManagedRuntime(
            layer: .discarding(.addFinalizer { _ in log.record("layer released") })
        )
        let (gate, started) = (Deferred(), Deferred())
        let request = gate.awaitValue.ensuring(runtime.disposeEffect).forkDetached()
            .flatMap { detached in started.succeed(detached) }
            .andThen(.never)
            .ensuring(Effect.yieldNow.andThen(log.record("former request cleaned up")))
        _ = runtime.runFork(request)
        let detached = try await value(started.awaitValue, as: Fiber.self)
        gate.open()
        _ = try await run(detached.join)
        #expect(log.entries == ["former request cleaned up", "layer released"])
    }

    @Test(
        "finishes request cleanup before releasing layer resources with",
        arguments: ["disposeEffect", "dispose"]
    )
    func requestCleanupComesFirst(method: String) async throws {
        let log = Log()
        let isOpen = Ref(false)
        let database = Effect.acquireRelease(acquire: isOpen.set(true).as("connection")) { _, _ in
            isOpen.set(false).andThen(log.record("pool closed"))
        }
        let runtime = ManagedRuntime(layer: .effect("Database", database))
        _ = try await run(runtime.contextEffect)
        let (gate, started) = (Deferred(), Deferred())
        let cleanup = gate.awaitValue.andThen(isOpen.get).flatMap(as: Bool.self) { open in
            log.record("request cleanup: \(open ? "Success" : "Failure")")
        }
        _ = runtime.runFork(
            Effect.service("Database")
                .andThen(started.succeed(()))
                .andThen(Effect.never.ensuring(cleanup))
        )
        _ = try await run(started.awaitValue)
        if method == "disposeEffect" {
            let disposing = try await forkImmediately(runtime.disposeEffect)
            gate.open()
            _ = try await run(disposing.join)
        } else {
            let disposing = Task { await runtime.dispose() }
            gate.open()
            await disposing.value
        }
        #expect(log.entries == ["request cleanup: Success", "pool closed"])
    }

    @Test("finishes the cleanup of a synchronous run that suspended before releasing the layer")
    func syncRunCleanupComesFirst() async throws {
        let log = Log()
        let isOpen = Ref(false)
        let database = Effect.acquireRelease(acquire: isOpen.set(true).as("connection")) { _, _ in
            isOpen.set(false).andThen(log.record("pool closed"))
        }
        let runtime = ManagedRuntime(layer: .effect("Database", database))
        _ = try await run(runtime.contextEffect)
        let (gate, started) = (Deferred(), Deferred())
        let cleanup = started.succeed(()).andThen(gate.awaitValue).andThen(isOpen.get)
            .flatMap(as: Bool.self) { open in
                log.record("request cleanup: \(open ? "Success" : "Failure")")
            }
        let exit = runtime.runSyncExit(
            Effect.service("Database").andThen(Effect.never.ensuring(cleanup))
        )
        #expect(exit.cause?.firstDefect is AsyncFiberDefect)
        _ = try await run(started.awaitValue)
        let disposing = Task { await runtime.dispose() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(log.entries.isEmpty, "the layer was released while the run's cleanup waited")
        gate.open()
        await disposing.value
        #expect(log.entries == ["request cleanup: Success", "pool closed"])
    }

    @Test("a synchronous run after disposal dies with RuntimeDisposedDefect")
    func syncRunAfterDisposal() async throws {
        let runtime = ManagedRuntime(layer: Self.releasing(Fixtures.Counter()))
        _ = try await run(runtime.contextEffect)
        await runtime.dispose()
        #expect(runtime.runSyncExit(.void).cause?.firstDefect is RuntimeDisposedDefect)
    }

    @Test("overlapping disposal with the exported context waits for layer release")
    func overlappingDisposalWaits() async throws {
        let (started, release) = (Deferred(), Deferred())
        let log = Log()
        let finalizer = started.succeed(()).andThen(release.awaitValue)
            .andThen(log.record("layer released"))
        let runtime = ManagedRuntime(layer: .discarding(.addFinalizer { _ in finalizer }))
        let context = try await value(runtime.contextEffect, as: Context.self)
        let first = try await forkImmediately(runtime.disposeEffect)
        _ = try await run(started.awaitValue)
        let second = try await forkImmediately(
            runtime.disposeEffect.providingContext(context)
                .andThen(log.record("second disposeEffect done"))
        )
        release.open()
        _ = try await run(first.join)
        _ = try await run(second.join)
        #expect(log.entries == ["layer released", "second disposeEffect done"])
    }

    @Test("a layer build interrupted by dispose can dispose the runtime")
    func interruptedBuildCanDispose() async throws {
        let cleaned = Fixtures.Counter()
        let started = Deferred()
        let reference = RuntimeReference()
        let build = Effect.suspend {
            started.open()
            return .never
        }
        let layer = Layer.discarding(
            build.ensuring(reference.disposeEffect.andThen(.sync { cleaned.increment() }))
        )
        let runtime = ManagedRuntime(layer: layer)
        reference.set(runtime)
        _ = runtime.runFork(.void)
        _ = try await run(started.awaitValue)
        await runtime.dispose()
        #expect(cleaned.value == 1)
    }

    @Test("a layer finalizer shared through a MemoMap can dispose the runtime releasing it")
    func sharedFinalizerCanDispose() async throws {
        let released = Fixtures.Counter()
        let reference = RuntimeReference()
        let layer = Layer.discarding(
            .addFinalizer { _ in
                reference.disposeEffect.andThen(.sync { released.increment() })
            }
        )
        // runtimeA builds the layer, but runtimeB holds the last reference to it.
        let runtimeA = ManagedRuntime(layer: layer)
        let runtimeB = ManagedRuntime(layer: layer, memoMap: runtimeA.memoMap)
        reference.set(runtimeB)
        _ = try await runtimeA.run(.void)
        _ = try await runtimeB.run(.void)
        await runtimeA.dispose()
        #expect(released.value == 0)
        await runtimeB.dispose()
        #expect(released.value == 1)
    }

    @Test("runtimes whose layer finalizers dispose each other can be disposed")
    func mutualDisposal() async throws {
        let (referenceA, referenceB) = (RuntimeReference(), RuntimeReference())
        let runtimeA = ManagedRuntime(
            layer: .discarding(.addFinalizer { _ in referenceB.disposeEffect })
        )
        let runtimeB = ManagedRuntime(
            layer: .discarding(.addFinalizer { _ in referenceA.disposeEffect })
        )
        referenceA.set(runtimeA)
        referenceB.set(runtimeB)
        _ = try await runtimeA.run(.void)
        _ = try await runtimeB.run(.void)
        await runtimeA.dispose()
        let afterB = await runtimeB.runExit(.void)
        #expect(afterB.cause?.firstDefect is RuntimeDisposedDefect)
    }

    @Test("completes sequential layer finalizers when disposeEffect is interrupted")
    func interruptedDisposalCompletes() async throws {
        let (started, release) = (Deferred(), Deferred())
        let log = Log()
        let layer = Layer.discarding(
            Effect.scope.flatMap(as: Scope.self) { scope in
                scope.addFinalizer(log.record("close database"))
                    .andThen(
                        scope.addFinalizer(
                            started.succeed(()).andThen(release.awaitValue)
                                .andThen(log.record("flush logs"))
                        )
                    )
            }
        )
        let runtime = ManagedRuntime(layer: layer)
        _ = try await run(runtime.contextEffect)
        let closing = try await forkImmediately(runtime.disposeEffect)
        _ = try await run(started.awaitValue)
        // Interrupt from a separate fiber so this one can release the finalizer.
        let interrupting = try await forkImmediately(closing.interrupt)
        release.open()
        _ = try await run(interrupting.join)
        _ = await closing.awaitExit()
        _ = try await run(runtime.disposeEffect)
        #expect(log.entries == ["flush logs", "close database"])
    }

    /// A layer whose release adds one to `released`.
    private static func releasing(_ released: Fixtures.Counter) -> Layer {
        .discarding(.addFinalizer { _ in .sync { released.increment() } })
    }
}
