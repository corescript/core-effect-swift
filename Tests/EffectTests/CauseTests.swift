import Effect
import Testing

/// The typed counterparts of Effect 4.1.7 `Cause.test.ts`: constructors, guards, extractors,
/// `map`, `combine` and `annotate` on `Cause<Failure>`.
@Suite("Cause<Failure>")
struct CauseTests {
    private let error = TestError("e")
    private let defect = TestError("boom")

    @Test("has no reasons")
    func empty() {
        let cause = Cause<TestError>.empty
        #expect(cause.isEmpty)
        #expect(cause.reasons.isEmpty)
    }

    @Test("creates a cause with a single Fail reason")
    func failure() {
        let cause = Cause.failure(error)
        #expect(cause.shape == "Fail(TestError(e))")
        #expect(cause.firstError == error)
        #expect(cause.failures == [error])
    }

    @Test("creates a cause with a single Die reason")
    func defectReason() {
        let cause = Cause<TestError>.defect(defect)
        #expect(cause.shape == "Die(TestError(boom))")
        #expect(cause.firstDefect?.value as? TestError == defect)
        #expect(cause.firstError == nil)
    }

    @Test("creates a cause with a single Interrupt reason")
    func interruption() {
        let cause = Cause<TestError>.interruption(fiberID: 7)
        #expect(cause.firstInterruptor == 7)
        #expect(cause.interruptors == [7])
        #expect(Cause<TestError>.interruption(fiberID: nil).interruptors.isEmpty)
    }

    @Test("creates a cause from an array of reasons")
    func fromReasons() {
        let cause = Cause<TestError>(reasons: [
            .failure(error), .defect(Defect(defect)), .interruption(fiberID: 1),
        ])
        #expect(cause.shape == "Fail(TestError(e)), Die(TestError(boom)), Interrupt")
        #expect(cause.hasFailures && cause.hasDefects && cause.hasInterrupts)
        #expect(!cause.hasInterruptsOnly)
    }

    @Test("returns true when all reasons are Interrupts")
    func interruptsOnly() {
        let cause = Cause.combine(
            Cause<TestError>.interruption(fiberID: 1),
            .interruption(fiberID: 2)
        )
        #expect(cause.hasInterruptsOnly)
        #expect(cause.interruptors == [1, 2])
        #expect(!Cause<TestError>.empty.hasInterruptsOnly)
    }

    @Test("findError returns success with the error value")
    func errorResult() throws {
        let cause = Cause.combine(.defect(defect), .failure(error))
        #expect(try cause.errorResult().get() == error)
        #expect(throws: Cause<TestError>.self) { try Cause<TestError>.empty.errorResult().get() }
    }

    @Test("findDefect returns success with the defect value")
    func defectResult() throws {
        let cause = Cause.combine(Cause.failure(error), .defect(defect))
        #expect(try cause.defectResult().get().value as? TestError == defect)
        #expect(throws: Cause<TestError>.self) { try Cause.failure(error).defectResult().get() }
    }

    @Test("map transforms error values in Fail reasons (data-first)")
    func mapErrorTransformsFailures() {
        let cause = Cause.failure(error).mapError { OtherError(code: $0.message.count) }
        #expect(cause.failures == [OtherError(code: 1)])
    }

    @Test("map does not affect Die or Interrupt reasons")
    func mapErrorKeepsOtherReasons() {
        let cause = Cause<TestError>(reasons: [
            .defect(Defect(defect)), .interruption(fiberID: 3), .failure(error),
        ])
        let mapped = cause.mapError { _ in OtherError(code: 1) }
        #expect(mapped.shape == "Die(TestError(boom)), Interrupt, Fail(OtherError(code: 1))")
    }

    @Test("combine merges two causes (data-first)")
    func combine() {
        let cause = Cause.combine(.failure(error), Cause.failure(TestError("f")))
        #expect(cause.failures == [error, TestError("f")])
        #expect(Cause.combine(.empty, .failure(error)).failures == [error])
        #expect(Cause.combine(.failure(error), .failure(error)).reasons.count == 1)
    }

    @Test("annotate attaches annotations to a cause (data-first)")
    func annotate() {
        let cause = Cause.failure(error)
        let annotated = cause.annotated(with: "span", "load")
        #expect(annotated.annotations["span"] as? String == "load")
        #expect(annotated.annotations.keys == ["span"])
        #expect(cause.annotations.isEmpty)
    }

    @Test("pretty renders every reason and the annotations")
    func formatted() {
        let cause = Cause.combine(Cause.failure(error), .defect(defect))
        #expect(cause.description == "Cause([Fail(TestError(e)), Die(TestError(boom))])")
        #expect(cause.formattedDescription().hasPrefix("Cause with 2 reasons:"))
    }

    @Test("Done carries the value a producer finished with")
    func done() async {
        let exit = await Effect.runExit(Effect<Int, Done<Int>, NoRequirements>.fail(Done(3)))
        #expect(exit.cause?.firstError?.value == 3)
    }
}
