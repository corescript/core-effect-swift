import Effect
import Synchronization
import Testing

/// The typed side of the error handling and observation tests in upstream `Layer.test.ts`: the
/// handlers see the layer's typed failure, `Cause<Failure>` and `Context<Out>`.
@Suite("Layer recovery")
struct LayerRecoveryTests {
    /// A layer of `ModuleTwo` that acquires the layer of `ModuleOne`, then fails with `error`.
    private func failingAfterLayer1(
        _ log: Log,
        _ error: TestError
    ) -> Layer<any ProvidesModuleTwo, TestError, NoRequirements> {
        let failing: Layer<any ProvidesModuleTwo, TestError, any ProvidesModuleOne> =
            LiveModuleTwo.layer(
                Effect.service(ModuleOneService.self).flatMap { _ in
                    Effect<LiveModuleTwo, TestError, NoRequirements>.fail(error).widen { $0 }
                }
            )
        return failing.providing(makeLayer1(log))
    }

    @Test("catch - uses an alternative layer")
    func catchUsesAlternative() async throws {
        let log = Log()
        let caught = Mutex<TestError?>(nil)
        let layer = failingAfterLayer1(log, TestError("failed!")).catch { error in
            caught.withLock { $0 = error }
            return makeLayer2(log)
        }
        let context = try await Effect.run(Effect.scoped(Layer.build(layer)))
        #expect(try await Effect.run(context.service(for: ModuleTwoService.self).two()) == 2)
        #expect(caught.withLock { $0 } == TestError("failed!"))
        #expect(
            log.entries == [
                "Acquiring Module 1", "Releasing Module 1", "Acquiring Module 2",
                "Releasing Module 2",
            ]
        )
    }

    @Test("catchCause recovers with a fallback layer and exposes the original cause")
    func catchCauseExposesCause() async throws {
        let causes = Mutex<[Cause<TestError>]>([])
        let failing = Layer<any ProvidesModuleOne, TestError, NoRequirements>.effect(
            ModuleOneService.self,
            Effect.fail(TestError("failed!"))
        )
        let layer = failing.catchCause { cause in
            causes.withLock { $0.append(cause) }
            return LiveModuleOne().asLayer()
        }
        let context = try await Effect.run(Effect.scoped(Layer.build(layer)))
        #expect(try await Effect.run(context.service(for: ModuleOneService.self).one()) == 1)
        let seen = causes.withLock { $0 }
        #expect(seen.count == 1)
        #expect(seen.first?.failures == [TestError("failed!")])
    }

    @Test("tap - executes effect with success services and preserves output")
    func tapPreservesOutput() async throws {
        let log = Log()
        let layer = makeLayer1(log).tap { context in
            context.service(for: ModuleOneService.self).one().flatMap { one in
                log.record("tap:\(one)")
            }
        }
        let context = try await Effect.run(Effect.scoped(Layer.build(layer)))
        #expect(try await Effect.run(context.service(for: ModuleOneService.self).one()) == 1)
        #expect(log.entries == ["Acquiring Module 1", "tap:1", "Releasing Module 1"])
    }

    @Test("tap runs a scoped effect in the layer's scope")
    func tapScoped() async throws {
        let log = Log()
        let layer = makeLayer1(log).tap { _ in
            Effect.addFinalizer(log.record("tap released"))
        }
        _ = try await Effect.run(Effect.scoped(Layer.build(layer)))
        #expect(
            log.entries == ["Acquiring Module 1", "tap released", "Releasing Module 1"]
        )
    }

    @Test("tapError - executes effect and preserves original error")
    func tapErrorPreservesError() async {
        let log = Log()
        let layer = Layer.discarding(Effect<Void, TestError, NoRequirements>.fail(TestError("x")))
            .tapError { error in log.record("tapError:\(error.message)").widenFailure() }
        let exit = await Effect.runExit(Effect.scoped(Layer.build(layer)))
        #expect(exit.cause?.firstError == TestError("x"))
        #expect(log.entries == ["tapError:x"])
    }

    @Test("tapCause - executes effect and preserves original cause")
    func tapCausePreservesCause() async {
        let log = Log()
        let layer = Layer.discarding(Effect<Void, Never, NoRequirements>.die(TestError("boom")))
            .tapCause { cause in log.record("tapCause:\(cause.hasDefects)") }
        let exit = await Effect.runExit(Effect.scoped(Layer.build(layer)))
        #expect(exit.hasDefects)
        #expect(log.entries == ["tapCause:true"])
    }

    @Test("orElse builds the fallback layer after a typed failure")
    func orElseFallback() async throws {
        let log = Log()
        let layer = failingAfterLayer1(log, TestError("failed!")).orElse { makeLayer2(log) }
        let context = try await Effect.run(Effect.scoped(Layer.build(layer)))
        #expect(try await Effect.run(context.service(for: ModuleTwoService.self).two()) == 2)
        #expect(log.entries.last == "Releasing Module 2")
    }

    @Test("orDie turns a build failure into a defect")
    func orDieDefect() async {
        let layer: Layer<any ProvidesModuleTwo, Never, NoRequirements> =
            failingAfterLayer1(Log(), TestError("fatal")).orDie
        let exit = await Effect.runExit(Effect.scoped(Layer.build(layer)))
        let defect = exit.cause?.firstDefect?.value as? TestError
        #expect(defect == TestError("fatal"))
    }
}
