import Effect
import Testing

/// The typed side of `describe("MemoMap")` in upstream `Layer.test.ts`: building into a scope
/// with `Layer.build(_:in:memoMap:)` and a memo map made with `MemoMap.make()`.
@Suite("Layer MemoMap")
struct LayerMemoMapTests {
    @Test("memoizes layer across builds")
    func memoizesAcrossBuilds() async throws {
        let log = Log()
        let layer1 = makeLayer1(log)
        let layer2 = makeDependentLayer2(log).providing(layer1)
        let program =
            #effect {
                let memoMap = #yield(MemoMap.make())
                let scope1 = #yield(CloseableScope.make())
                let scope2 = #yield(CloseableScope.make())
                _ = #yield(Layer.build(layer1, in: scope1, memoMap: memoMap))
                let context = #yield(Layer.build(layer2, in: scope2, memoMap: memoMap))
                #yield(scope2.close(.succeed(())))
                _ = #yield(Layer.build(layer2, in: scope1, memoMap: memoMap))
                #yield(scope1.close(.succeed(())))
                return #yield(context.service(for: ModuleTwoService.self).two())
            } as Effect<Int, Never, NoRequirements>
        #expect(try await Effect.run(program) == 2)
        #expect(
            log.entries == [
                "Acquiring Module 1", "Acquiring Module 2", "Releasing Module 2",
                "Acquiring Module 2", "Releasing Module 2", "Releasing Module 1",
            ]
        )
    }

    @Test("layers are not released early")
    func notReleasedEarly() async throws {
        let log = Log()
        let layer1 = makeLayer1(log)
        let layer2 = makeLayer2(log).providing(layer1) { $0 }
        let memoMap = MemoMap()
        let scope1 = CloseableScope()
        let scope2 = CloseableScope()
        let program = Layer.build(layer1, in: scope1, memoMap: memoMap)
            .andThen(Layer.build(layer2, in: scope2, memoMap: memoMap))
            .andThen(scope1.close(.succeed(())))
            .andThen(scope2.close(.succeed(())))
        try await Effect.run(program)
        #expect(
            log.entries == [
                "Acquiring Module 1", "Acquiring Module 2", "Releasing Module 2",
                "Releasing Module 1",
            ]
        )
    }

    @Test("build(_:in:) keeps the services' resources until the scope closes")
    func buildInScope() async throws {
        let log = Log()
        let scope = CloseableScope()
        let context = try await Effect.run(Layer.build(makeLayer1(log), in: scope))
        #expect(try await Effect.run(context.service(for: ModuleOneService.self).one()) == 1)
        #expect(log.entries == ["Acquiring Module 1"])
        try await Effect.run(scope.close(.succeed(())))
        #expect(log.entries == ["Acquiring Module 1", "Releasing Module 1"])
    }

    @Test("build fails with the layer's typed failure and needs its requirements")
    func buildFailure() async {
        let failing: Layer<any ProvidesModuleTwo, TestError, any ProvidesModuleOne> =
            LiveModuleTwo.layer(
                Effect.service(ModuleOneService.self).flatMap { _ in
                    Effect<LiveModuleTwo, TestError, NoRequirements>.fail(TestError("built"))
                        .widen { $0 }
                }
            )
        let scoped: ScopedEffect<Context<any ProvidesModuleTwo>, TestError, any ProvidesModuleOne> =
            Layer.build(failing)
        let program = Effect.scoped(scoped).providing(makeLayer1(Log()))
        let exit = await Effect.runExit(program)
        #expect(exit.cause?.firstError == TestError("built"))
    }

    @Test("CurrentMemoMap is unset outside a layer and set for the effects a layer provides")
    func currentMemoMap() async throws {
        let isSet = Effect.reference(References.CurrentMemoMap.self).map { $0 != nil }
        let isSetUnderModuleOne = Effect.service(ModuleOneService.self).flatMap { _ in isSet }
        #expect(try await Effect.run(isSet) == false)
        #expect(try await Effect.run(isSetUnderModuleOne.providing(makeLayer1(Log()))) == true)
        #expect(try await Effect.run(isSet.locally(References.CurrentMemoMap.self, MemoMap())))
        let unsetInside = isSetUnderModuleOne.locally(References.CurrentMemoMap.self, nil)
        #expect(try await Effect.run(unsetInside.providing(makeLayer1(Log()))) == false)
    }
}
