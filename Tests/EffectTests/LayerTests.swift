import Effect
import Testing

/// The typed side of upstream `Layer.test.ts` (CS-0001 §7): building, sharing, fresh layers,
/// vertical wiring and memo maps, through `Layer<Out, Failure, In>` and `Context<Out>`.
@Suite("Layer")
struct LayerTests {
    private let acquire1 = "Acquiring Module 1"
    private let acquire2 = "Acquiring Module 2"
    private let acquire3 = "Acquiring Module 3"
    private let release1 = "Releasing Module 1"
    private let release2 = "Releasing Module 2"
    private let release3 = "Releasing Module 3"

    @Test("sharing with merge")
    func sharingWithMerge() async throws {
        let log = Log()
        let layer = makeLayer1(log)
        let merged = #mergeLayers(
            as: (any ProvidesModuleTwo & ProvidesModuleThree).self,
            makeDependentLayer2(log).providing(layer),
            makeLayer3(log).providing(layer) { $0 }
        )
        _ = try await Effect.run(Effect.scoped(Layer.build(merged)))
        #expect(log.entries.filter { $0 == acquire1 }.count == 1)
        #expect(log.entries.first == acquire1)
        #expect(log.entries.last == release1)
    }

    @Test("finalizers")
    func finalizers() async throws {
        let log = Log()
        let merged = #mergeLayers(
            as: (any ProvidesModuleOne & ProvidesModuleTwo).self,
            makeLayer1(log),
            makeLayer2(log)
        )
        _ = try await Effect.run(Effect.scoped(Layer.build(merged)))
        #expect(Set(log.entries.prefix(2)) == [acquire1, acquire2])
        #expect(Set(log.entries.suffix(2)) == [release1, release2])
    }

    @Test("fresh with merge")
    func freshWithMerge() async throws {
        let log = Log()
        let layer = makeLayer1(log)
        let merged = #mergeLayers(
            as: (any ProvidesModuleTwo & ProvidesModuleThree).self,
            makeDependentLayer2(log).providing(layer),
            makeLayer3(log).providing(Layer.fresh(layer)) { $0 }
        )
        _ = try await Effect.run(Effect.scoped(Layer.build(merged)))
        #expect(log.entries.filter { $0 == acquire1 }.count == 2)
        #expect(log.entries.filter { $0 == release1 }.count == 2)
    }

    @Test("fresh with provide")
    func freshWithProvide() async throws {
        let log = Log()
        let layer = makeLayer1(log)
        let wired = Layer.fresh(layer).providing(layer) { $0 }
        _ = try await Effect.run(Effect.scoped(Layer.build(wired)))
        #expect(log.entries == [acquire1, acquire1, release1, release1])
    }

    @Test("finalizers with provide")
    func finalizersWithProvide() async throws {
        let log = Log()
        let wired = makeLayer2(log).providing(makeLayer1(log)) { $0 }
        _ = try await Effect.run(Effect.scoped(Layer.build(wired)))
        #expect(log.entries == [acquire1, acquire2, release2, release1])
    }

    @Test("finalizers with multiple layers with provideTo")
    func finalizersWithMultipleLayers() async throws {
        let log = Log()
        let wired = makeLayer3(log)
            .providing(makeLayer2(log)) { $0 }
            .providing(makeLayer1(log)) { $0 }
        _ = try await Effect.run(Effect.scoped(Layer.build(wired)))
        #expect(log.entries == [acquire1, acquire2, acquire3, release3, release2, release1])
    }

    @Test("orDie does not interfere with sharing")
    func orDieSharing() async throws {
        let log = Log()
        let layer1 = makeLayer1(log)
        let wired = makeLayer3(log)
            .providing(layer1) { $0 }
            .providing(makeLayer2(log)) { $0 }
            .providing(layer1.orDie) { $0 }
        _ = try await Effect.run(Effect.scoped(Layer.build(wired)))
        #expect(log.entries.first == acquire1)
        #expect(Set(log.entries[1..<3]) == [acquire2, acquire3])
        #expect(Set(log.entries[3..<5]) == [release2, release3])
        #expect(log.entries.last == release1)
    }

    @Test("providing satisfies the requirements of the layer it wires")
    func providingDependency() async throws {
        let log = Log()
        let wired: Layer<any ProvidesModuleTwo, Never, NoRequirements> =
            makeDependentLayer2(log).providing(makeLayer1(log))
        let context = try await Effect.run(Effect.scoped(Layer.build(wired)))
        let two = context.service(for: ModuleTwoService.self).two()
        #expect(try await Effect.run(two) == 2)
        #expect(log.entries == [acquire1, acquire2, release2, release1])
    }

    @Test("providing takes an infallible dependency into a failing layer")
    func providingInfallibleDependency() async throws {
        let failing: Layer<any ProvidesModuleThree, TestError, any ProvidesModuleOne> =
            LiveModuleThree.layer(
                Effect.service(ModuleOneService.self).flatMap { _ in
                    Effect<LiveModuleThree, TestError, NoRequirements>.fail(TestError("three"))
                        .widen { $0 }
                }
            )
        let merged = #mergeLayers(
            as: (any ProvidesModuleOne & ProvidesModuleTwo).self,
            makeLayer1(Log()),
            makeLayer2(Log())
        )
        let exact = failing.providing(makeLayer1(Log()))
        let subset = failing.providing(merged) { $0 }
        for layer in [exact, subset] {
            let exit = await Effect.runExit(Effect.scoped(Layer.build(layer)))
            #expect(exit.cause?.firstError == TestError("three"))
        }
    }

    @Test("sync, discarding and empty build their services when the layer builds")
    func constructors() async throws {
        let log = Log()
        let synced = Layer.sync(ModuleOneService.self) {
            log.append("make")
            return LiveModuleOne()
        }
        let discarded = Layer.discarding(
            Effect.addFinalizer(log.record("released")).andThen(log.record("ran"))
        )
        #expect(log.entries.isEmpty)
        let context = try await Effect.run(Effect.scoped(Layer.build(synced)))
        #expect(try await Effect.run(context.service(for: ModuleOneService.self).one()) == 1)
        _ = try await Effect.run(Effect.scoped(Layer.build(discarded)))
        let empty = try await Effect.run(Effect.scoped(Layer.build(Layer.empty)))
        #expect(empty.optionalService(for: ModuleOneService.self) == nil)
        #expect(log.entries == ["make", "ran", "released"])
    }

    @Test("discarding fails the build with the effect's typed failure")
    func discardingFailure() async {
        let layer = Layer.discarding(Effect<Void, TestError, NoRequirements>.fail(TestError("no")))
        let exit = await Effect.runExit(Effect.scoped(Layer.build(layer)))
        #expect(exit.cause?.firstError == TestError("no"))
    }
}
