import CoreEffect
import Effect
import Testing

/// CS-0001 "Interop Between Layers" and gate 2's third bullet: typed and erased effects compose
/// both ways through module selectors, and a mismatched boundary assertion is a
/// `TypeMismatchDefect`, never a crash.
@Suite("Interop between CoreEffect and Effect")
struct InteropTests {
    @Test("a typed effect erases to the CoreEffect effect it runs as")
    func typedToErased() async throws {
        let typed: Effect::Effect<Int, TestError, NoRequirements> = .succeed(41)
        let erased: CoreEffect::Effect = typed.eraseToCoreEffect().map { ($0 as? Int ?? 0) + 1 }
        #expect(try await CoreEffect::Effect.run(erased) as? Int == 42)
    }

    @Test("an erased effect asserted as typed runs with its value and Swift error")
    func erasedToTyped() async throws {
        let value = Effect::Effect(erased: CoreEffect::Effect.succeed("cart"), as: String.self)
        #expect(try await Effect::Effect.run(value) == "cart")
        let failure = Effect::Effect(erased: CoreEffect::Effect.fail(TestError("e")), as: Int.self)
        let exit = await Effect::Effect.runExit(failure)
        #expect(exit.cause?.firstError as? TestError == TestError("e"))
    }

    @Test("an exact assertion keeps the typed failure")
    func exactAssertion() async {
        let typed = Effect::Effect(
            erased: CoreEffect::Effect.fail(TestError("e")),
            as: Int.self,
            failure: TestError.self,
            requiring: NoRequirements.self
        )
        #expect(await Effect::Effect.runExit(typed).cause?.firstError == TestError("e"))
    }

    @Test("a mismatched success is a TypeMismatchDefect")
    func mismatchedSuccess() async {
        let typed = Effect::Effect(erased: CoreEffect::Effect.succeed("text"), as: Int.self)
        let defect = await Effect::Effect.runExit(typed).cause?.firstDefect?.value
        let mismatch = defect as? TypeMismatchDefect
        #expect(mismatch?.expected == "Swift.Int")
        #expect(mismatch?.actual == "Swift.String")
    }

    @Test("a mismatched failure is a TypeMismatchDefect")
    func mismatchedFailure() async {
        let typed = Effect::Effect(
            erased: CoreEffect::Effect.fail(OtherError(code: 1)),
            as: Int.self,
            failure: TestError.self,
            requiring: NoRequirements.self
        )
        let cause = await Effect::Effect.runExit(typed).cause
        #expect(cause?.hasFailures == false)
        #expect(cause?.firstDefect?.value is TypeMismatchDefect)
        let notAnError = Effect::Effect(erased: CoreEffect::Effect.fail("text"), as: Int.self)
        #expect(
            await Effect::Effect.runExit(notAnError).cause?.firstDefect?.value is TypeMismatchDefect
        )
    }

    @Test("an erased Done reads as a typed Done")
    func done() async {
        let typed = Effect::Effect(
            erased: CoreEffect::Effect.done(7),
            as: Int.self,
            failure: Done<Int>.self,
            requiring: NoRequirements.self
        )
        #expect(await Effect::Effect.runExit(typed).cause?.firstError?.value == 7)
    }

    @Test("an erased Done reads as Done<Void> or Done<any Sendable> where any Error is expected")
    func doneAsAnyError() async {
        let ended = Effect::Effect(erased: CoreEffect::Effect.done(), as: Int.self)
        let endedError = await Effect::Effect.runExit(ended).cause?.firstError
        #expect(endedError is Done<Void>)
        let finished = Effect::Effect(erased: CoreEffect::Effect.done("last"), as: Int.self)
        let finishedError = await Effect::Effect.runExit(finished).cause?.firstError
        #expect((finishedError as? Done<any Sendable>)?.value as? String == "last")
    }

    @Test("retry feeds a schedule over any Error the typed Done an erased Done stands for")
    func retryFeedsTypedDone() async {
        let runs = RunCounter()
        let ended = Effect::Effect(
            erased: CoreEffect::Effect.sync { _ = runs.increment() }.andThen(.done()),
            as: Int.self
        )
        let schedule = Schedule<Int, any Error, Never, NoRequirements>.recurs(1)
            .while { $0.input is Done<Void> }
        _ = await Effect::Effect.runExit(ended.retry(schedule))
        #expect(runs.value == 2)
    }

    @Test("init(optional:orFailWith:) makes its failure only when it runs")
    func optionalFailsLazily() async {
        let calls = RunCounter()
        let effect = Effect::Effect<Int, TestError, NoRequirements>(
            optional: nil,
            orFailWith: TestError("\(calls.increment())")
        )
        #expect(calls.value == 0)
        #expect(await Effect::Effect.runExit(effect).cause?.firstError == TestError("1"))
        #expect(calls.value == 1)
    }
}
