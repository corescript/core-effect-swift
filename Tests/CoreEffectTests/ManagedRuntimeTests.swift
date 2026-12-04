import CoreEffect
import Synchronization
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/ManagedRuntime.test.ts`, plus the CS-0001 §8
/// contract: lazy, deduplicated builds, cached outcomes and Swift task cancellation.
@Suite("ManagedRuntime", .timeLimit(.minutes(1)))
struct ManagedRuntimeTests {
    typealias Fixtures = LayerFixtures

    @Test("memoizes the layer build")
    func memoizesTheBuild() async throws {
        let builds = Fixtures.Counter()
        let runtime = ManagedRuntime(layer: .discarding(.sync { builds.increment() }))
        _ = try await runtime.run(.void)
        _ = try await runtime.run(.void)
        await runtime.dispose()
        #expect(builds.value == 1)
    }

    @Test("provides context")
    func providesContext() async throws {
        let runtime = ManagedRuntime(layer: .succeed("string", "test"))
        let result = try await runtime.run(.service("string"))
        await runtime.dispose()
        #expect(result as? String == "test")
    }

    @Test("allows sharing a MemoMap")
    func sharesAMemoMap() async throws {
        let builds = Fixtures.Counter()
        let layer = Layer.discarding(.sync { builds.increment() })
        let runtimeA = ManagedRuntime(layer: layer)
        let runtimeB = ManagedRuntime(layer: layer, memoMap: runtimeA.memoMap)
        _ = try await runtimeA.run(.void)
        _ = try await runtimeB.run(.void)
        await runtimeA.dispose()
        await runtimeB.dispose()
        #expect(builds.value == 1)
    }

    @Test("can be built synchronously")
    func buildsSynchronously() throws {
        let runtime = ManagedRuntime(layer: .succeed("string", "test"))
        let services = try Box(try Effect.runSync(runtime.contextEffect)).unbox(as: Context.self)
        #expect(services["string"] as? String == "test")
        let other = ManagedRuntime(layer: .succeed("string", "test"))
        #expect(try other.runSync(.service("string")) as? String == "test")
    }

    @Test("supports await using")
    func disposeReleasesTheLayer() async throws {
        let released = Fixtures.Counter()
        let layer = Layer.discarding(.addFinalizer { _ in .sync { released.increment() } })
        let runtime = ManagedRuntime(layer: layer)
        _ = try await runtime.run(.void)
        #expect(released.value == 0)
        await runtime.dispose()
        #expect(released.value == 1)
    }

    @Test("fibers are interrupted on dispose")
    func disposeInterruptsFibers() async throws {
        let runtime = ManagedRuntime(layer: .empty)
        let fiber = runtime.runFork(.never)
        await runtime.dispose()
        let exit = try #require(fiber.poll())
        #expect(exit.hasInterrupts)
    }

    @Test("concurrent runs wait for one lazy build")
    func concurrentRunsShareTheBuild() async throws {
        let builds = Fixtures.Counter()
        let (started, gate) = (Deferred(), Deferred())
        let make = Effect.sync { builds.increment() }
            .tap { _ in started.succeed(()).andThen(gate.awaitValue) }
        let runtime = ManagedRuntime(layer: .effect("Service", make))
        #expect(builds.value == 0)
        async let services = withThrowingTaskGroup(of: Box.self) { group in
            for _ in 0..<8 {
                group.addTask { Box(try await runtime.run(.service("Service"))) }
            }
            return try await group.reduce(into: [Box]()) { $0.append($1) }
        }
        _ = try await run(started.awaitValue)
        gate.open()
        let values = try await services.compactMap { $0.value as? Int }
        #expect(values == Array(repeating: 1, count: 8))
        #expect(builds.value == 1)
        await runtime.dispose()
    }

    @Test("caches the build failure for every run")
    func cachesTheFailure() async throws {
        let builds = Fixtures.Counter()
        let layer = Layer.discarding(
            .suspend {
                builds.increment()
                return .fail("down")
            }
        )
        let runtime = ManagedRuntime(layer: layer)
        let first = await runtime.runExit(.void)
        let second = await runtime.runExit(.void)
        #expect(first.cause?.firstError as? String == "down")
        #expect(second.cause?.firstError as? String == "down")
        #expect(builds.value == 1)
    }

    @Test("dispose releases the layer's resources in reverse order of acquisition")
    func disposeReleasesInReverse() async throws {
        let log = Log()
        let layer = Fixtures.module(3, log)
            .providing(Fixtures.module(2, log))
            .providing(Fixtures.module(1, log))
        let runtime = ManagedRuntime(layer: layer)
        _ = try await runtime.run(.void)
        let acquired = [1, 2, 3].map(Fixtures.acquiring)
        #expect(log.entries == acquired)
        await runtime.dispose()
        #expect(log.entries == acquired + [3, 2, 1].map(Fixtures.releasing))
    }

    @Test("dispose during a build interrupts it, releases what it acquired and fails later runs")
    func disposeDuringABuild() async throws {
        let log = Log()
        let started = Deferred()
        let make = Effect.acquireRelease(acquire: log.record("acquire")) { _, _ in
            log.record("release")
        }
        let runtime = ManagedRuntime(
            layer: .effect("Service", make.andThen(started.succeed(())).andThen(.never))
        )
        let request = runtime.runFork(.service("Service"))
        _ = try await run(started.awaitValue)
        await runtime.dispose()
        #expect(log.entries == ["acquire", "release"])
        #expect(request.poll()?.hasInterrupts == true)
        let later = await runtime.runExit(.void)
        #expect(later.cause?.firstDefect as? RuntimeDisposedDefect == RuntimeDisposedDefect())
        let synchronous = runtime.runSyncExit(.void)
        #expect(synchronous.cause?.firstDefect is RuntimeDisposedDefect)
    }

    @Test("cancelling the calling task interrupts the run and waits for its finalizers")
    func cancellationInterruptsTheRun() async throws {
        let log = Log()
        let started = Deferred()
        let runtime = ManagedRuntime(layer: .empty)
        let task = Task {
            _ = try await runtime.run(
                started.succeed(()).andThen(.never).ensuring(log.record("finalized"))
            )
        }
        _ = try await run(started.awaitValue)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(log.entries == ["finalized"])
    }

    @Test("runs its fibers on the runtime's executor")
    func runsOnTheExecutor() async throws {
        let fifo = FIFOExecutor(label: "runtime")
        let runtime = ManagedRuntime(layer: .empty, executor: fifo)
        let scheduler = try Box(try await runtime.run(.reference(References.scheduler)))
            .unbox(as: Scheduler.self)
        #expect(scheduler.executor as? FIFOExecutor === fifo)
        await runtime.dispose()
    }
}

/// A runtime that a layer refers to before the runtime exists.
final class RuntimeReference: Sendable {
    private let runtime = Mutex<ManagedRuntime?>(nil)

    func set(_ runtime: ManagedRuntime) {
        self.runtime.withLock { $0 = runtime }
    }

    /// An effect that disposes the runtime set by the time it runs.
    var disposeEffect: Effect {
        .suspend {
            guard let runtime = self.runtime.withLock({ $0 }) else { return .die("no runtime") }
            return runtime.disposeEffect
        }
    }
}
