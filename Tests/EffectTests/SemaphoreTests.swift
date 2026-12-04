import Effect
import Testing

/// Typed `Semaphore` and `Semaphore.Partitioned`, ported from Effect 4.1.7
/// `packages/effect/test/Semaphore.test.ts` and `PartitionedSemaphore.test.ts`: the erased tests
/// cover fairness and permit accounting; these cover what the types add, the guarded effect's
/// value, typed failure and requirements passing through, and scoped permits.
@Suite("Semaphore (typed)")
struct SemaphoreTests {
    @Test("takeIfAvailable acquires permits when they are available")
    func takeIfAvailable() async throws {
        let semaphore = try await Effect.run(Semaphore.make(permits: 2))
        #expect(try await Effect.run(semaphore.takeIfAvailable(2)))
        #expect(try await Effect.run(semaphore.takeIfAvailable(1)) == false)
        #expect(try await Effect.run(semaphore.release(2)) == 2)
    }

    @Test("takeScoped holds permits until the scope closes")
    func takeScoped() async throws {
        let semaphore = Semaphore(permits: 2)
        let held: ScopedEffect<Bool, Never, NoRequirements> = semaphore.takeScoped(2)
            .andThen(semaphore.takeIfAvailable(1))
        #expect(try await Effect.run(Effect.scoped(held)) == false)
        #expect(try await Effect.run(semaphore.takeIfAvailable(2)))
    }

    @Test("module-level combinators delegate to the instance api")
    func combinators() async throws {
        let semaphore = Semaphore(permits: 1)
        #expect(try await Effect.run(semaphore.take(1)) == 1)
        #expect(try await Effect.run(semaphore.release(1)) == 1)
        _ = try await Effect.run(semaphore.resize(permits: 2))
        #expect(try await Effect.run(semaphore.withPermit(Effect.succeed(1))) == 1)
        #expect(try await Effect.run(semaphore.withPermits(2, Effect.succeed(2))) == 2)
        let available = semaphore.withPermitsIfAvailable(1, Effect.succeed("ok"))
        #expect(try await Effect.run(available) == "ok")
        _ = try await Effect.run(semaphore.take(2))
        #expect(try await Effect.run(semaphore.withPermitsIfAvailable(1, Effect.succeed(3))) == nil)
        #expect(try await Effect.run(semaphore.releaseAll) == 2)
    }

    @Test("withPermits keeps the effect's typed failure and requirements")
    func withPermitsTypes() async throws {
        let semaphore = Semaphore(permits: 1)
        let failing: Effect<Int, TestError, NoRequirements> = semaphore.withPermit(
            Effect<Int, TestError, NoRequirements>.fail(TestError("boom"))
        )
        #expect(await runExit(failing).cause?.firstError == TestError("boom"))
        let stepped: Effect<Int?, Never, any ProvidesStep> = semaphore.withPermitsIfAvailable(
            1,
            Effect.step
        )
        #expect(try await Effect.run(stepped.providingService(StepService.self, 7)) == 7)
        #expect(try await Effect.run(semaphore.takeIfAvailable(1)))
    }

    @Test("withPermits on a scoped effect stays scoped")
    func withPermitsScoped() async throws {
        let semaphore = Semaphore(permits: 1)
        let log = Log()
        let resource = Effect.acquireRelease(acquire: log.record("acquire").as(5)) { _, _ in
            log.record("release")
        }
        let guarded: ScopedEffect<Int, Never, NoRequirements> = semaphore.withPermit(resource)
        #expect(try await Effect.run(Effect.scoped(guarded.tap { _ in log.record("use") })) == 5)
        #expect(log.entries == ["acquire", "use", "release"])
    }

    @Test("Partitioned: module-level combinators delegate to the instance api")
    func partitionedCombinators() async throws {
        let semaphore = try await Effect.run(Semaphore.Partitioned<String>.make(permits: 2))
        #expect(semaphore.capacity == 2)
        #expect(try await Effect.run(semaphore.available) == 2)
        _ = try await Effect.run(semaphore.take(1, forKey: "a"))
        #expect(try await Effect.run(semaphore.available) == 1)
        #expect(try await Effect.run(semaphore.withPermit(forKey: "a", Effect.succeed(1))) == 1)
        #expect(try await Effect.run(semaphore.release(1)) == 2)
        let two = semaphore.withPermits(2, forKey: "b", Effect.succeed(2))
        #expect(try await Effect.run(two) == 2)
        let available = semaphore.withPermitsIfAvailable(1, Effect.succeed("ok"))
        #expect(try await Effect.run(available) == "ok")
    }

    @Test("Partitioned: withPermitsIfAvailable does not block or run when unavailable")
    func partitionedIfAvailable() async throws {
        let semaphore = Semaphore.Partitioned<Int>(permits: 1)
        let log = Log()
        _ = try await Effect.run(semaphore.take(1, forKey: 0))
        let result = semaphore.withPermitsIfAvailable(1, log.record("ran").as("ok"))
        #expect(try await Effect.run(result) == nil)
        #expect(log.entries.isEmpty)
    }

    @Test("Partitioned: withPermits keeps the effect's typed failure and requirements")
    func partitionedTypes() async throws {
        let semaphore = Semaphore.Partitioned<String>(permits: 1)
        let failing: Effect<Int, TestError, NoRequirements> = semaphore.withPermits(
            1,
            forKey: "a",
            Effect<Int, TestError, NoRequirements>.fail(TestError("boom"))
        )
        #expect(await runExit(failing).cause?.firstError == TestError("boom"))
        let stepped: Effect<Int, Never, any ProvidesStep> = semaphore.withPermit(
            forKey: "b",
            Effect.step
        )
        #expect(try await Effect.run(stepped.providingService(StepService.self, 3)) == 3)
        #expect(try await Effect.run(semaphore.available) == 1)
    }
}
