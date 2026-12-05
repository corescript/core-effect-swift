import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Layer.test.ts`, describe "Layer": sharing,
/// finalization, `fresh` and interruption.
@Suite("Layer", .timeLimit(.minutes(1)))
struct LayerTests {
    typealias Fixtures = LayerFixtures

    @Test("layers can be acquired in parallel")
    func acquiredInParallel() async throws {
        let latch = Deferred()
        let blocked = Layer.discarding(.never)
        let acquired = Layer.discarding(
            .acquireRelease(acquire: latch.succeed(())) { _, _ in .void }
        )
        let fiber = try await value(
            Fixtures.buildScoped(.merge([blocked, acquired])).forkDetached(),
            as: Fiber.self
        )
        _ = try await run(latch.awaitValue)
        let exit = try await value(fiber.interrupt, as: Exit.self)
        #expect(exit.hasInterrupts)
    }

    @Test("sharing with merge")
    func sharingWithMerge() async throws {
        let log = Log()
        let layer = Fixtures.module(1, log)
        _ = try await run(Fixtures.buildScoped(.merge([layer, layer])))
        #expect(log.entries == [Fixtures.acquiring(1), Fixtures.releasing(1)])
    }

    @Test("preserves a failure when a shared layer build is interrupted", arguments: [true, false])
    func sharedBuildInterrupted(dies: Bool) async throws {
        let sharedStarted = Deferred()
        let outerStarted = Deferred()
        let shared = Layer.effect("Shared", sharedStarted.succeed(()).andThen(.never))
        let failure: Effect = dies ? .die("layer defect") : .fail("layer failure")
        let dying = Layer.effect(
            "Dying",
            Effect.all([sharedStarted.awaitValue, outerStarted.awaitValue])
                .andThen(.yieldNow)
                .andThen(failure)
        )
        let runtime = Layer.effect(
            "Runtime",
            Effect.all([.service("Shared"), .service("Dying")]).as(true)
        )
        .providing(.merge([shared, dying]))
        let outerShared = Layer { memoMap, scope in
            sharedStarted.awaitValue
                .andThen(outerStarted.succeed(()))
                .andThen(shared.build(with: memoMap, in: scope))
        }
        let exit = await runExit(Fixtures.buildScoped(.merge([runtime, outerShared])))
        #expect(dies ? exit.hasDefects : exit.cause?.hasFailures == true)
    }

    @Test("sharing itself with merge")
    func sharingItselfWithMerge() async throws {
        let service = Token()
        let layer = Layer.succeed("Service1", service)
        let context = try await value(
            Fixtures.buildScoped(.merge([.merge([layer, layer]), layer])),
            as: Context.self
        )
        #expect(context["Service1"] as? Token === service)
    }

    @Test("suspend is lazy")
    func suspendIsLazy() async throws {
        let evaluated = Fixtures.Counter()
        let layer = Layer.suspend {
            evaluated.increment()
            return .succeed("Service1", Token())
        }
        #expect(evaluated.value == 0)
        _ = try await run(Fixtures.buildScoped(layer))
        #expect(evaluated.value == 1)
        _ = try await run(Fixtures.buildScoped(layer))
        #expect(evaluated.value == 2)
    }

    @Test("suspend preserves sharing")
    func suspendPreservesSharing() async throws {
        let log = Log()
        let evaluated = Fixtures.Counter()
        let layer = Layer.suspend {
            evaluated.increment()
            return Fixtures.module(1, log)
        }
        _ = try await run(Fixtures.buildScoped(.merge([layer, layer])))
        #expect(evaluated.value == 1)
        #expect(log.entries == [Fixtures.acquiring(1), Fixtures.releasing(1)])
    }

    @Test("finalizers")
    func finalizers() async throws {
        let log = Log()
        let layer = Layer.merge([Fixtures.module(1, log), Fixtures.module(2, log)])
        _ = try await run(Fixtures.buildScoped(layer))
        let entries = log.entries
        #expect(Set(entries.prefix(2)) == [Fixtures.acquiring(1), Fixtures.acquiring(2)])
        #expect(Set(entries.suffix(2)) == [Fixtures.releasing(1), Fixtures.releasing(2)])
    }

    @Test("fresh with merge")
    func freshWithMerge() async throws {
        let log = Log()
        let layer = Fixtures.module(1, log)
        _ = try await run(Fixtures.buildScoped(.merge([layer, .fresh(layer)])))
        #expect(log.entries == acquiredAndReleasedTwice)
    }

    @Test("fresh with provide")
    func freshWithProvide() async throws {
        let log = Log()
        let layer = Fixtures.module(1, log)
        _ = try await run(Fixtures.buildScoped(Layer.fresh(layer).providing(layer)))
        #expect(log.entries == acquiredAndReleasedTwice)
    }

    @Test("with multiple layers")
    func withMultipleLayers() async throws {
        let log = Log()
        let layer = Fixtures.module(1, log)
        let env = Layer.merge([.merge([layer, layer]), .fresh(.merge([layer, layer]))])
        _ = try await run(Fixtures.buildScoped(env))
        #expect(log.entries == acquiredAndReleasedTwice)
    }

    @Test("with identical fresh layers")
    func withIdenticalFreshLayers() async throws {
        let log = Log()
        let (layer1, layer2, layer3) = (
            Fixtures.module(1, log), Fixtures.module(2, log), Fixtures.module(3, log)
        )
        let env = Layer.merge([layer2, .fresh(layer3.providing(layer1))])
            .providing(.fresh(layer1))
        _ = try await Fixtures.runInOrder(Fixtures.buildScoped(env))
        #expect(
            log.entries == [
                Fixtures.acquiring(1), Fixtures.acquiring(2), Fixtures.acquiring(1),
                Fixtures.acquiring(3), Fixtures.releasing(3), Fixtures.releasing(1),
                Fixtures.releasing(2), Fixtures.releasing(1),
            ]
        )
    }

    @Test("interruption with merge")
    func interruptionWithMerge() async throws {
        let log = Log()
        let env = Layer.merge([Fixtures.module(1, log), Fixtures.module(2, log)])
        try await interruptBuild(env, log, modules: [1, 2])
    }

    @Test("interruption with provide")
    func interruptionWithProvide() async throws {
        let log = Log()
        let env = Fixtures.module(2, log).providing(Fixtures.module(1, log))
        try await interruptBuild(env, log, modules: [1, 2])
    }

    @Test("interruption with multiple layers")
    func interruptionWithMultipleLayers() async throws {
        let log = Log()
        let layer1 = Fixtures.module(1, log)
        let env = Layer.merge([Fixtures.module(3, log).providing(layer1), Fixtures.module(2, log)])
            .providing(layer1)
        try await interruptBuild(env, log, modules: [1, 2, 3])
    }

    @Test("finalizers with provide")
    func finalizersWithProvide() async throws {
        let log = Log()
        _ = try await run(
            Fixtures.buildScoped(Fixtures.module(2, log).providing(Fixtures.module(1, log)))
        )
        #expect(
            log.entries == [
                Fixtures.acquiring(1), Fixtures.acquiring(2),
                Fixtures.releasing(2), Fixtures.releasing(1),
            ]
        )
    }

    @Test("finalizers with multiple layers with provideTo")
    func finalizersWithMultipleProvides() async throws {
        let log = Log()
        let env = Fixtures.module(3, log)
            .providing(Fixtures.module(2, log))
            .providing(Fixtures.module(1, log))
        _ = try await run(Fixtures.buildScoped(env))
        #expect(
            log.entries == [
                Fixtures.acquiring(1), Fixtures.acquiring(2), Fixtures.acquiring(3),
                Fixtures.releasing(3), Fixtures.releasing(2), Fixtures.releasing(1),
            ]
        )
    }

    @Test("orDie does not interfere with sharing")
    func orDieKeepsSharing() async throws {
        let log = Log()
        let layer1 = Fixtures.module(1, log)
        let env = Fixtures.module(3, log)
            .providing(layer1)
            .providing(Fixtures.module(2, log))
            .providing(layer1.orDie)
        _ = try await run(Fixtures.buildScoped(env))
        let entries = log.entries
        #expect(entries.count == 6)
        #expect(entries.first == Fixtures.acquiring(1))
        #expect(Set(entries[1..<3]) == [Fixtures.acquiring(2), Fixtures.acquiring(3)])
        #expect(Set(entries[3..<5]) == [Fixtures.releasing(3), Fixtures.releasing(2)])
        #expect(entries.last == Fixtures.releasing(1))
    }

    @Test("launch keeps the layer open until interrupted and then finalizes")
    func launchKeepsTheLayerOpen() async throws {
        let log = Log()
        let fiber = try await forkImmediately(Layer.launch(Fixtures.module(1, log)))
        #expect(log.entries == [Fixtures.acquiring(1)])
        _ = try await run(fiber.interrupt)
        #expect(log.entries == [Fixtures.acquiring(1), Fixtures.releasing(1)])
    }

    private var acquiredAndReleasedTwice: [String] {
        [
            Fixtures.acquiring(1), Fixtures.acquiring(1),
            Fixtures.releasing(1), Fixtures.releasing(1),
        ]
    }

    /// Interrupts a build of `env` at once and expects every module it acquired to be released.
    private func interruptBuild(_ env: Layer, _ log: Log, modules: [Int]) async throws {
        let build = Fixtures.buildScoped(env).forkChild()
        _ = try await run(build.flatMap(as: Fiber.self) { $0.interrupt })
        let entries = log.entries
        for module in modules where entries.contains(Fixtures.acquiring(module)) {
            #expect(entries.contains(Fixtures.releasing(module)))
        }
    }
}
