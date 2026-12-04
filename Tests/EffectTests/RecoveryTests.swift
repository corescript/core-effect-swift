import Effect
import Testing

/// Typed error management, ported from Effect 4.1.7 `Effect.test.ts` (`describe("catch")`,
/// `describe("typed recovery with mixed causes")`, `catchCause`, `catchDefect`, `sandbox`,
/// `ignore`, `option`, `result`, `mapBoth`, `tapError`, `tapCause`, `tapDefect`), with CS-0001
/// §1's recovery semantics.
@Suite("Typed error management")
struct RecoveryTests {
    private typealias Program = Effect<String, TestError, NoRequirements>

    private static let error = TestError("MixedError")
    private static let defect = TestError("boom")

    private static let recoveries: [(String, @Sendable (Program) -> Program)] = [
        ("catch", { $0.catch { _ in .succeed("recovered") } }),
        ("catchIf", { $0.catchIf({ _ in true }, handler: { _ in .succeed("recovered") }) }),
        ("orElse", { $0.orElse { .succeed("recovered") } }),
    ]

    @Test("catchTag")
    func catchTag() async throws {
        func recover(_ message: String) -> Effect<Int, TestError, NoRequirements> {
            Effect.fail(TestError(message))
                .catchIf({ $0.message == "A" }, handler: { _ in .succeed(1) })
                .catchIf({ $0.message == "B" }, handler: { _ in .succeed(2) })
                .orElse { .succeed(3) }
        }
        #expect(try await Effect.run(recover("A")) == 1)
        #expect(try await Effect.run(recover("B")) == 2)
        #expect(try await Effect.run(recover("C")) == 3)
    }

    @Test("catch first argument as failure")
    func catchChangesTheFailureType() async {
        let recovered: Effect<Int, OtherError, NoRequirements> = Effect<
            Int, TestError, NoRequirements
        >
        .fail(TestError("e1"))
        .catch { error in .fail(OtherError(code: error.message.count)) }
        #expect(await runExit(recovered).cause?.firstError == OtherError(code: 2))
    }

    @Test("typed recovery with mixed causes: defects take precedence over typed errors")
    func defectsTakePrecedence() async {
        let failAndDie = Cause<TestError>.combine(.failure(Self.error), .defect(Self.defect))
        for (name, recover) in Self.recoveries {
            let exit = await runExit(recover(.failCause(failAndDie)))
            #expect(
                exit.shape == "Failure(Die(TestError(MixedError)), Die(TestError(boom)))",
                "\(name)"
            )
        }
        let orDie = await runExit(Program.failCause(failAndDie).orDie)
        #expect(orDie.shape == "Failure(Die(TestError(MixedError)), Die(TestError(boom)))")
    }

    @Test("typed recovery with mixed causes: interrupts beside a typed error do not block recovery")
    func interruptsDoNotBlockRecovery() async throws {
        let cause = Cause<TestError>.combine(.failure(Self.error), .interruption(fiberID: 1))
        for (name, recover) in Self.recoveries {
            #expect(try await Effect.run(recover(.failCause(cause))) == "recovered", "\(name)")
        }
    }

    @Test("typed recovery with mixed causes: error mapping keeps defects and interrupts")
    func mapErrorKeepsDefectsAndInterrupts() async {
        let cause = Cause<TestError>(reasons: [
            .failure(Self.error), .interruption(fiberID: 1), .defect(Defect(Self.defect)),
        ])
        let exit = await runExit(Program.failCause(cause).mapError { _ in OtherError(code: 1) })
        #expect(exit.shape == "Failure(Fail(OtherError(code: 1)), Interrupt, Die(TestError(boom)))")
    }

    @Test("catchCause sees defects and interruptions")
    func catchCause() async throws {
        let fromDefect = Program.die(Self.defect).catchCause { cause in
            Effect<String, Never, NoRequirements>.succeed(cause.shape)
        }
        #expect(try await Effect.run(fromDefect) == "Die(TestError(boom))")
        let fromInterrupt = Effect<String, Never, NoRequirements>.interrupt.catchCause { cause in
            .succeed("interrupted: \(cause.hasInterruptsOnly)")
        }
        #expect(try await Effect.run(fromInterrupt) == "interrupted: true")
    }

    @Test("catchDefect recovers from a defect and passes failures through")
    func catchDefect() async throws {
        let recovered = Program.die(Self.defect).catchDefect { defect in
            .succeed("\(defect)")
        }
        #expect(try await Effect.run(recovered) == "TestError(boom)")
        let failed = await runExit(Program.fail(Self.error).catchDefect { _ in .succeed("no") })
        #expect(failed.cause?.firstError == Self.error)
    }

    @Test("orElseSucceed, orDie and ignore")
    func fallbacks() async throws {
        #expect(
            try await Effect.run(Program.fail(Self.error).orElseSucceed("fallback")) == "fallback"
        )
        #expect(
            await runExit(Program.fail(Self.error).orDie).shape
                == "Failure(Die(TestError(MixedError)))"
        )
        let ignored: Effect<Void, Never, NoRequirements> = Program.fail(Self.error).ignore
        #expect(await runExit(ignored).isSuccess)
        #expect(await runExit(Program.die(Self.defect).ignore).hasDefects)
    }

    @Test("option and result capture typed failures")
    func asOptionalAndResult() async throws {
        #expect(try await Effect.run(Program.fail(Self.error).asOptional) == nil)
        #expect(try await Effect.run(Program.succeed("a").asOptional) == "a")
        let result = try await Effect.run(Program.fail(Self.error).asResult)
        #expect(throws: Self.error) { try result.get() }
        #expect(await runExit(Program.die(Self.defect).asResult).hasDefects)
    }

    @Test("exit reifies every outcome and never fails")
    func exit() async throws {
        let exit = try await Effect.run(Program.fail(Self.error).exit)
        #expect(exit.shape == "Failure(Fail(TestError(MixedError)))")
        #expect(try await Effect.run(Program.succeed("a").exit).shape == #"Success("a")"#)
    }

    @Test("sandbox exposes the cause and unsandbox restores it")
    func sandbox() async {
        let sandboxed: Effect<String, Cause<TestError>, NoRequirements> = Program.die(Self.defect)
            .sandbox
        let exit = await runExit(sandboxed)
        #expect(exit.cause?.firstError?.shape == "Die(TestError(boom))")
        #expect(await runExit(sandboxed.unsandbox()).shape == "Failure(Die(TestError(boom)))")
        let caught = sandboxed.catch { cause in .succeed("caught \(cause.hasDefects)") }
        #expect(await runExit(caught).shape == #"Success("caught true")"#)
    }

    @Test("mapBoth transforms the failure and the value")
    func mapBoth() async throws {
        let mapped = Program.succeed("ab").mapBoth(
            onFailure: { _ in OtherError(code: 0) },
            onSuccess: { $0.count }
        )
        #expect(try await Effect.run(mapped) == 2)
    }

    @Test("tapError, tapCause and tapDefect observe the failure and keep it")
    func taps() async {
        let log = Log()
        let failed = Program.fail(Self.error)
            .tapError { error in log.record("error \(error.message)").widenFailure() }
            .tapCause { cause in log.record("cause \(cause.failures.count)").widenFailure() }
        #expect(await runExit(failed).cause?.firstError == Self.error)
        let died = Program.die(Self.defect)
            .tapError { _ in log.record("not a typed failure").widenFailure() }
            .tapDefect { defect in log.record("defect \(defect)").widenFailure() }
        #expect(await runExit(died).hasDefects)
        #expect(log.entries == ["error MixedError", "cause 1", "defect TestError(boom)"])
    }
}
