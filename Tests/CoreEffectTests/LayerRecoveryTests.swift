import CoreEffect
import Synchronization
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Layer.test.ts`, describe "Layer": recovery and
/// observation, plus `orElse` and `retry`, which CS-0001 §7 adds from Effect 3.
@Suite("Layer recovery", .timeLimit(.minutes(1)))
struct LayerRecoveryTests {
    typealias Fixtures = LayerFixtures

    @Test("catch - uses an alternative layer")
    func catchUsesAnAlternative() async throws {
        let log = Log()
        let env = Layer.discarding(.fail("failed!"))
            .providingMerge(Fixtures.module(1, log))
            .catch { _ in Fixtures.module(2, log) }
        _ = try await run(Fixtures.buildScoped(env))
        #expect(
            log.entries == [
                Fixtures.acquiring(1), Fixtures.releasing(1),
                Fixtures.acquiring(2), Fixtures.releasing(2),
            ]
        )
    }

    @Test("catchCause recovers with a fallback layer and exposes the original cause")
    func catchCauseRecovers() async throws {
        let causes = Mutex<[Cause]>([])
        let service = Token()
        let env = Layer.effect("Service1", .fail("failed!")).catchCause { cause in
            causes.withLock { $0.append(cause) }
            return .succeed("Service1", service)
        }
        let context = try await value(Fixtures.buildScoped(env), as: Context.self)
        #expect(context["Service1"] as? Token === service)
        let seen = causes.withLock { $0 }
        #expect(seen.count == 1)
        #expect(seen.first?.hasFailures == true)
    }

    @Test("tap - executes effect with success services and preserves output")
    func tapPreservesOutput() async throws {
        let log = Log()
        let env = Fixtures.module(1, log).tap { context in
            log.record("tap:\(context["Service1"] ?? "none")")
        }
        let context = try await value(Fixtures.buildScoped(env), as: Context.self)
        #expect(context["Service1"] as? Int == 1)
        #expect(log.entries == [Fixtures.acquiring(1), "tap:1", Fixtures.releasing(1)])
    }

    @Test("tapError - executes effect and preserves original error")
    func tapErrorPreservesTheError() async throws {
        let log = Log()
        let env = Layer.discarding(.fail("failed!")).tapError { error in
            log.record("tapError:\(error)")
        }
        let exit = await runExit(Fixtures.buildScoped(env))
        #expect(exit.cause?.firstError as? String == "failed!")
        #expect(log.entries == ["tapError:failed!"])
    }

    @Test("tapCause - executes effect and preserves original cause")
    func tapCausePreservesTheCause() async throws {
        let log = Log()
        let env = Layer.discarding(.die("boom")).tapCause { cause in
            log.record("tapCause:\(cause.hasDefects)")
        }
        let exit = await runExit(Fixtures.buildScoped(env))
        #expect(exit.hasDefects)
        #expect(log.entries == ["tapCause:true"])
    }

    @Test("orElse builds the fallback layer after a typed failure")
    func orElseUsesTheFallback() async throws {
        let log = Log()
        let env = Layer.discarding(.fail("failed!")).orElse { Fixtures.module(2, log) }
        let context = try await value(Fixtures.buildScoped(env), as: Context.self)
        #expect(context["Service2"] as? Int == 2)
        #expect(log.entries == [Fixtures.acquiring(2), Fixtures.releasing(2)])
    }

    @Test("orElse does not recover a defect")
    func orElseKeepsDefects() async throws {
        let env = Layer.discarding(.die("boom")).orElse { .empty }
        let exit = await runExit(Fixtures.buildScoped(env))
        #expect(exit.cause?.firstDefect as? String == "boom")
    }

    @Test("orDie turns a build failure into a defect")
    func orDieTurnsFailuresIntoDefects() async throws {
        let exit = await runExit(Fixtures.buildScoped(Layer.discarding(.fail("failed!")).orDie))
        #expect(exit.cause?.firstDefect as? String == "failed!")
        #expect(exit.cause?.hasFailures == false)
    }

    @Test("retry builds the layer anew after a failure, releasing the failed attempt first")
    func retryRebuilds() async throws {
        let log = Log()
        let attempts = Fixtures.Counter()
        let acquire = Effect.acquireRelease(acquire: .sync { attempts.increment() }) {
            attempt,
            _ in log.record("release \(attempt)")
        }
        let build = acquire.flatMap(as: Int.self) { attempt in
            log.record("acquire \(attempt)")
                .andThen(attempt == 1 ? .fail("transient") : .succeed(attempt))
        }
        let env = Layer.effect("Resource", build).retry(Recurs(times: 1))
        let context = try await value(Fixtures.buildScoped(env), as: Context.self)
        #expect(context["Resource"] as? Int == 2)
        #expect(log.entries == ["acquire 1", "release 1", "acquire 2", "release 2"])
    }

    @Test("retry fails with the last error once the policy stops")
    func retryGivesUp() async throws {
        let attempts = Fixtures.Counter()
        let env = Layer.effect("Resource", .suspend { .fail("attempt \(attempts.increment())") })
            .retry(Recurs(times: 2))
        let exit = await runExit(Fixtures.buildScoped(env))
        #expect(exit.cause?.firstError as? String == "attempt 3")
        #expect(attempts.value == 3)
    }
}
