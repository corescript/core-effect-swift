import CoreEffect
import Testing

/// Gate 4: managed runtimes start and dispose under concurrent runs, and storms of Swift task
/// cancellations hit fibers that Swift tasks await; every layer built and every resource
/// acquired must be released exactly once, after its fiber's finalizers.
@Suite("Stress: runtimes and Swift cancellation", .timeLimit(.minutes(1)))
struct RuntimeStressTests {
    @Test("concurrent runs and disposal build the layer at most once and release what they build")
    func concurrentRunsAndDisposal() async {
        for _ in 0..<100 {
            let (built, released) = (Gauge(), Gauge())
            let layer = Layer.effect(
                "Pool",
                .acquireRelease(
                    acquire: built.adding().as("pool"),
                    release: { _, _ in released.adding() }
                )
            )
            let runtime = ManagedRuntime(layer: layer)
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<16 {
                    group.addTask { _ = await runtime.runExit(.service("Pool")) }
                }
                group.addTask { await runtime.dispose() }
            }
            await runtime.dispose()
            #expect(built.value <= 1)
            #expect(built.value == released.value)
        }
    }

    @Test("cancelling Swift tasks awaiting runExit interrupts each fiber and finalizes it once")
    func cancellationStormAfterStartup() async throws {
        let count = 1000
        let (acquired, released) = (Gauge(), Gauge())
        let allAcquired = Deferred()
        let acquire = Effect.sync { acquired.add() }.flatMap(as: Int.self) { total in
            total == count ? allAcquired.succeed(()) : .void
        }
        let tasks = (0..<count).map { _ in
            Task { await Effect.runExit(asyncResource(acquire, released)) }
        }
        _ = try await run(allAcquired.awaitValue)
        await cancel(tasks)
        for task in tasks { #expect(await task.value.cause?.hasInterruptsOnly == true) }
        #expect(released.value == count)
    }

    @Test("cancelling Swift tasks as they start runExit finalizes every acquired resource once")
    func cancellationStormDuringStartup() async {
        let (acquired, released) = (Gauge(), Gauge())
        let tasks = (0..<1000).map { _ in
            Task { await Effect.runExit(asyncResource(acquired.adding(), released)) }
        }
        await cancel(tasks)
        for task in tasks { #expect(await task.value.cause?.hasInterruptsOnly == true) }
        #expect(acquired.value == released.value)
    }
}

/// A resource acquired with `acquire`, held until interrupted, and released by an asynchronous
/// finalizer that counts the release once it has resumed.
private func asyncResource(_ acquire: Effect, _ released: Gauge) -> Effect {
    .acquireUseRelease(
        acquire: acquire,
        release: { _, _ in Effect.async { await Task.yield() }.andThen(released.adding()) },
        use: { _ in .never }
    )
}

/// Cancels every task from four concurrent tasks.
private func cancel(_ tasks: [Task<Exit, Never>]) async {
    await withTaskGroup(of: Void.self) { group in
        for slice in 0..<4 {
            group.addTask {
                for (index, task) in tasks.enumerated() where index % 4 == slice { task.cancel() }
            }
        }
    }
}
