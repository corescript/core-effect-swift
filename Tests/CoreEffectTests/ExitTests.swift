import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Exit.test.ts`, plus the CS-0001 §2 API.
@Suite("Exit")
struct ExitTests {
    @Test("toString")
    func description() {
        #expect(Exit.succeed(1).description == "Success(1)")
        #expect(Exit.fail("error").description == #"Failure(Cause([Fail("error")]))"#)
        #expect(Exit.die("error").description == #"Failure(Cause([Die("error")]))"#)
        #expect(Exit.interrupt(fiberID: 1).description == "Failure(Cause([Interrupt(1)]))")
        #expect(Exit.interrupt(fiberID: nil).description == "Failure(Cause([Interrupt(nil)]))")
    }

    @Test("error mapping keeps defects and interrupts")
    func mapErrorKeepsDefectsAndInterrupts() {
        let exit = Exit.failCause(
            Cause(reasons: [
                .failure(Box("error")), .interruption(fiberID: 1), .defect(Box(TestError("boom"))),
            ])
        )
        let mapped = exit.mapError { _ in "mapped" }
        #expect(
            mapped.description
                == #"Failure(Cause([Fail("mapped"), Interrupt(1), Die(TestError(boom))]))"#
        )
    }

    @Test("queries")
    func queries() {
        #expect(Exit.succeed(1).isSuccess)
        #expect(Exit.fail("e").isFailure)
        #expect(Exit.die("d").hasDefects)
        #expect(Exit.interrupt(fiberID: 1).hasInterrupts)
        #expect(Exit.succeed(1).cause == nil)
        #expect(Exit.fail("e").cause?.firstError as? String == "e")
    }

    @Test("map transforms a success and keeps a failure")
    func map() {
        #expect(Exit.succeed(1).map { ($0 as! Int) + 1 }.description == "Success(2)")
        #expect(Exit.fail("e").map { _ in 0 }.description == #"Failure(Cause([Fail("e")]))"#)
    }

    @Test("match calls the handler for the outcome")
    func match() {
        let success = Exit.succeed(1).match(onFailure: { _ in "failure" }, onSuccess: { "\($0)" })
        let failure = Exit.fail("e").match(onFailure: { _ in "failure" }, onSuccess: { "\($0)" })
        #expect(success == "1")
        #expect(failure == "failure")
    }

    @Test("asVoidAll combines every failure")
    func asVoidAll() {
        #expect(Exit.asVoidAll([.succeed(1), .succeed(2)]).isSuccess)
        let combined = Exit.asVoidAll([.succeed(1), .fail("a"), .die("b")])
        #expect(combined.description == #"Failure(Cause([Fail("a"), Die("b")]))"#)
    }

    @Test("result and value interoperate with Swift errors")
    func swiftInterop() throws {
        #expect(try Exit.succeed(1).value() as? Int == 1)
        #expect(throws: TestError("e")) { try Exit.fail(TestError("e")).value() }
        #expect(throws: CancellationError.self) { try Exit.interrupt(fiberID: 1).value() }
        #expect(throws: Cause.self) { try Exit.die(TestError("d")).value() }
        #expect(throws: Cause.self) { try Exit.fail("not a Swift error").value() }
        #expect(try Exit.succeed(2).result.get() as? Int == 2)
    }
}
