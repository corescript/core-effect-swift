import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `Effect.test.ts`: `describe("error handling")`, `describe("catch")`,
/// `describe("typed recovery with mixed causes")` and `describe("catchCause")`.
@Suite("Effect error handling")
struct ErrorHandlingTests {
    private static let error = TestError("MixedError")
    private static let defect = TestError("boom")

    private static let recoveries: [(String, @Sendable (Effect) -> Effect)] = [
        ("catch", { $0.catch { _ in .succeed("recovered") } }),
        ("catchIf", { $0.catchIf({ _ in true }, { _ in .succeed("recovered") }) }),
        ("orElse", { $0.orElse { .succeed("recovered") } }),
    ]

    @Test("catchTag")
    func catchTag() async throws {
        func recover(_ error: String) -> Effect {
            Effect.fail(error)
                .catchIf({ $0 as? String == "A" }) { _ in .succeed(1) }
                .catchIf({ $0 as? String == "B" }) { _ in .succeed(2) }
                .orElse { .succeed(3) }
        }
        #expect(try await value(recover("A"), as: Int.self) == 1)
        #expect(try await value(recover("B"), as: Int.self) == 2)
        #expect(try await value(recover("C"), as: Int.self) == 3)
    }

    @Test("catchIf with refinement")
    func catchIfLeavesOtherFailures() async {
        let exit = await runExit(
            Effect.fail("ErrorB").catchIf({ $0 as? String == "ErrorA" }) { .succeed($0) }
        )
        #expect(exit.shape == #"Failure(Fail("ErrorB"))"#)
    }

    @Test("catch first argument as success")
    func catchSuccess() async throws {
        #expect(try await value(Effect.succeed(1).catch { _ in .fail("e2") }, as: Int.self) == 1)
    }

    @Test("catch first argument as failure")
    func catchFailure() async {
        let exit = await runExit(Effect.fail("e1").catch { _ in .fail("e2") })
        #expect(exit.shape == #"Failure(Fail("e2"))"#)
    }

    @Test("typed recovery with mixed causes: defects take precedence over typed errors")
    func defectsTakePrecedence() async {
        let failAndDie = Cause(reasons: [.failure(Box(Self.error)), .defect(Box(Self.defect))])
        let failInterruptAndDie = Cause(reasons: [
            .failure(Box(Self.error)), .interruption(fiberID: 1), .defect(Box(Self.defect)),
        ])
        let orDie: @Sendable (Effect) -> Effect = { $0.orDie }
        for (name, recover) in Self.recoveries + [("orDie", orDie)] {
            let first = await runExit(recover(.failCause(failAndDie)))
            #expect(
                first.shape == "Failure(Die(TestError(MixedError)), Die(TestError(boom)))",
                "\(name)"
            )
            let second = await runExit(recover(.failCause(failInterruptAndDie)))
            #expect(
                second.shape
                    == "Failure(Die(TestError(MixedError)), Interrupt, Die(TestError(boom)))",
                "\(name)"
            )
        }
    }

    @Test("typed recovery with mixed causes: interrupts beside a typed error do not block recovery")
    func interruptsDoNotBlockRecovery() async {
        let cause = Cause(reasons: [.failure(Box(Self.error)), .interruption(fiberID: 1)])
        for (name, recover) in Self.recoveries {
            #expect(await runExit(recover(.failCause(cause))).isSuccess, "\(name)")
        }
    }

    @Test("typed recovery with mixed causes: error mapping keeps defects and interrupts")
    func mapErrorKeepsDefectsAndInterrupts() async {
        let cause = Cause(reasons: [
            .failure(Box(Self.error)), .interruption(fiberID: 1), .defect(Box(Self.defect)),
        ])
        for effect in [Effect.failCause(cause), .suspend { .failCause(cause) }] {
            let exit = await runExit(effect.mapError { _ in "mapped" })
            #expect(exit.shape == #"Failure(Fail("mapped"), Interrupt, Die(TestError(boom)))"#)
        }
    }

    @Test("catchCause recovers from Effect.interrupt with the current fiber as interruptor")
    func catchCauseRecoversInterrupt() async throws {
        let effect = Effect.fiberID.flatMap(as: Int.self) { id in
            Effect.interrupt.catchCause { .succeed($0) }.map(as: Cause.self) {
                $0.interruptors == [id]
            }
        }
        #expect(try await value(effect, as: Bool.self))
    }

    @Test("catchCause repeated throwing handlers do not overflow the stack and run finalizers")
    func throwingHandlersAreStackSafe() {
        var program = Effect.die("initial")
        for _ in 0..<20_000 {
            program = program.catchCause { _ in throw TestError("handler defect") }
        }
        let log = Log()
        let exit = Effect.runSyncExit(program.ensuring(log.record("finalized")))
        #expect(exit.shape == "Failure(Die(TestError(handler defect)))")
        #expect(log.entries == ["finalized"])
    }

    @Test("catchCause first argument as success")
    func catchCauseSuccess() async throws {
        #expect(
            try await value(Effect.succeed(1).catchCause { _ in .fail("e2") }, as: Int.self) == 1
        )
    }

    @Test("catchCause first argument as failure")
    func catchCauseFailure() async {
        let exit = await runExit(Effect.fail("e1").catchCause { _ in .fail("e2") })
        #expect(exit.shape == #"Failure(Fail("e2"))"#)
    }

    @Test("catchCause sees defects and interruptions")
    func catchCauseSeesEverything() async throws {
        let defect = Effect.die("bug").catchCause { .succeed($0.shape) }
        #expect(try await value(defect, as: String.self) == #"Die("bug")"#)
    }

    @Test("catchDefect recovers from a defect and passes failures through")
    func catchDefect() async throws {
        #expect(try await value(Effect.die(1).catchDefect { .succeed($0) }, as: Int.self) == 1)
        let failure = await runExit(Effect.fail("e").catchDefect { _ in .succeed(0) })
        #expect(failure.shape == #"Failure(Fail("e"))"#)
    }

    @Test("suspend treats a thrown value as a defect")
    func suspendThrowIsDefect() async {
        let exit = await runExit(Effect.suspend { throw TestError("boom") })
        #expect(exit.shape == "Failure(Die(TestError(boom)))")
    }

    @Test("try turns a thrown error into a typed failure")
    func tryFails() async {
        let exit = await runExit(Effect.try { throw TestError("boom") })
        #expect(exit.shape == "Failure(Fail(TestError(boom)))")
    }

    @Test("exit reifies every outcome and never fails")
    func exitReifies() async throws {
        let exits = try await value(
            Effect.all([
                Effect.succeed(1).exit, Effect.fail("e").exit, Effect.die("d").exit,
                Effect.interrupt.exit,
            ]),
            as: [Any].self
        )
        let shapes = exits.compactMap { ($0 as? Exit)?.shape }
        #expect(
            shapes == [
                "Success(1)", #"Failure(Fail("e"))"#, #"Failure(Die("d"))"#, "Failure(Interrupt)",
            ]
        )
    }

    @Test("foldCause runs onFailure or onSuccess")
    func foldCause() async throws {
        let onSuccess = Effect.succeed(1).foldCause(
            onFailure: { _ in .succeed("failure") },
            onSuccess: { .succeed("success \($0)") }
        )
        let onFailure = Effect.fail("e").foldCause(
            onFailure: { .succeed("failure \($0.shape)") },
            onSuccess: { _ in .succeed("success") }
        )
        #expect(try await value(onSuccess, as: String.self) == "success 1")
        #expect(try await value(onFailure, as: String.self) == #"failure Fail("e")"#)
    }
}
