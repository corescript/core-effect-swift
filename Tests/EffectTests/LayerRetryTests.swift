import Effect
import Testing

/// Typed `Layer.retry(_:)`: the schedule sees the layer's typed failures, each attempt rebuilds
/// the layer after releasing the failed one, and the layer fails with the last error.
@Suite("Layer retry")
struct LayerRetryTests {
    /// A layer of `ModuleTwo` that acquires a resource numbered by attempt, then fails with
    /// `TestError("attempt n")` on every attempt `fails` accepts.
    private func attempts(
        _ log: Log,
        failingWhen fails: @escaping @Sendable (Int) -> Bool
    ) -> Layer<any ProvidesModuleTwo, TestError, NoRequirements> {
        let count = Ref(0)
        let resource = Effect.acquireRelease(acquire: count.updateAndGet { $0 + 1 }) { attempt, _ in
            log.record("release \(attempt)")
        }
        return LiveModuleTwo.layer(
            #scopedEffect(failing: TestError.self) {
                let attempt = #yield(resource)
                #yield(log.record("acquire \(attempt)"))
                if fails(attempt) { throw TestError("attempt \(attempt)") }
                return LiveModuleTwo(base: attempt)
            }
        )
    }

    @Test("retry builds the layer anew after a failure, releasing the failed attempt first")
    func retryRebuilds() async throws {
        let log = Log()
        let layer = attempts(log) { $0 == 1 }.retry(.recurs(1))
        let context = try await Effect.run(Effect.scoped(Layer.build(layer)))
        #expect(try await Effect.run(context.service(for: ModuleTwoService.self).two()) == 3)
        #expect(log.entries == ["acquire 1", "release 1", "acquire 2", "release 2"])
    }

    @Test("retry fails with the last error once the schedule stops")
    func retryGivesUp() async {
        let layer = attempts(Log()) { _ in true }.retry(.recurs(2))
        let exit = await Effect.runExit(Effect.scoped(Layer.build(layer)))
        #expect(exit.cause?.failures == [TestError("attempt 3")])
    }

    @Test("retry feeds the schedule the layer's typed failures")
    func retryFeedsTypedFailures() async {
        let layer = attempts(Log()) { _ in true }
            .retry(Schedule.recurs(5).while { $0.input != TestError("attempt 2") })
        let exit = await Effect.runExit(Effect.scoped(Layer.build(layer)))
        #expect(exit.cause?.failures == [TestError("attempt 2")])
    }
}
