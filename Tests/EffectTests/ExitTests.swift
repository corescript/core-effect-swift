import Effect
import Testing

/// The typed counterparts of Effect 4.1.7 `Exit.test.ts`, plus CS-0001's Swift interop:
/// `result`, `Result(exit)`, `value()` and `Effect(exit)`.
@Suite("Exit<Success, Failure>")
struct ExitTests {
    private let error = TestError("e")

    @Test("queries")
    func queries() {
        let success = Exit<Int, TestError>.succeed(1)
        #expect(success.isSuccess && !success.isFailure && success.cause == nil)
        let failure = Exit<Int, TestError>.fail(error)
        #expect(failure.isFailure && failure.cause?.firstError == error)
        #expect(Exit<Int, TestError>.die(error).hasDefects)
        #expect(Exit<Int, TestError>.interrupt(fiberID: 1).hasInterrupts)
        #expect(Exit<Void, TestError>.void.isSuccess)
    }

    @Test("map transforms a success and keeps a failure")
    func map() {
        #expect(Exit<Int, TestError>.succeed(1).map { $0 + 1 }.shape == "Success(2)")
        #expect(
            Exit<Int, TestError>.fail(error).map { $0 + 1 }.shape == "Failure(Fail(TestError(e)))"
        )
    }

    @Test("mapError transforms the failure and keeps a success")
    func mapError() {
        let mapped = Exit<Int, TestError>.fail(error).mapError { _ in OtherError(code: 2) }
        #expect(mapped.cause?.firstError == OtherError(code: 2))
        #expect(Exit<Int, TestError>.succeed(1).mapError { _ in OtherError(code: 2) }.isSuccess)
    }

    @Test("match calls the handler for the outcome")
    func match() {
        let described = Exit<Int, TestError>.fail(error).match(
            onFailure: { "failure \($0.failures.count)" },
            onSuccess: { "success \($0)" }
        )
        #expect(described == "failure 1")
    }

    @Test("asVoidAll combines every failure")
    func asVoidAll() {
        let exits: [Exit<Int, TestError>] = [.succeed(1), .fail(error), .fail(TestError("f"))]
        #expect(Exit.asVoidAll(exits).cause?.failures == [error, TestError("f")])
        #expect(Exit<Int, TestError>.asVoidAll([.succeed(1), .succeed(2)]).isSuccess)
    }

    @Test("result and Result(exit) carry the value or the cause")
    func result() throws {
        #expect(try Exit<Int, TestError>.succeed(1).result.get() == 1)
        let result = Result(Exit<Int, TestError>.fail(error))
        #expect(throws: Cause<TestError>.self) { try result.get() }
    }

    @Test("value throws the failure, CancellationError, or the whole cause")
    func value() throws {
        #expect(try Exit<Int, TestError>.succeed(1).value() == 1)
        #expect(throws: error) { try Exit<Int, TestError>.fail(error).value() }
        #expect(throws: CancellationError.self) {
            try Exit<Int, TestError>.interrupt(fiberID: 1).value()
        }
        #expect(throws: CauseError<TestError>.self) {
            try Exit<Int, TestError>.die(TestError("boom")).value()
        }
        let mixed = Exit<Int, TestError>.failCause(
            .combine(.failure(error), .interruption(fiberID: 1))
        )
        #expect(throws: CauseError<TestError>.self) { try mixed.value() }
    }

    @Test("Effect(exit) ends as the exit did")
    func effectFromExit() async {
        #expect(await runExit(Effect(Exit<Int, TestError>.succeed(1))).shape == "Success(1)")
        let failed = await runExit(Effect(exit: Exit<Int, TestError>.fail(error)))
        #expect(failed.shape == "Failure(Fail(TestError(e)))")
    }
}
