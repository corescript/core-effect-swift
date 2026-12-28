import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Cause.test.ts`: the extractors, `map`,
/// `combine` and `annotate`.
@Suite("Cause extractors")
struct CauseExtractorTests {
    @Test("findError returns success with the error value")
    func findErrorSuccess() throws {
        let value = try Cause.failure("error").errorResult().get()
        #expect(value as? String == "error")
    }

    @Test("findError returns failure when no Fail reason exists")
    func findErrorFailure() {
        #expect(throws: Cause.self) { try Cause.defect("defect").errorResult().get() }
    }

    @Test("findErrorOption returns None when no Fail reason exists")
    func findErrorOptionNone() {
        #expect(Cause.defect("defect").firstError == nil)
        #expect(Cause.empty.firstError == nil)
    }

    @Test("findDefect returns success with the defect value")
    func findDefectSuccess() throws {
        #expect(try Cause.defect("defect").defectResult().get() as? String == "defect")
    }

    @Test("findDefect returns failure when no Die reason exists")
    func findDefectFailure() {
        #expect(throws: Cause.self) { try Cause.failure("error").defectResult().get() }
    }

    @Test("findInterrupt returns success with the first Interrupt reason")
    func findInterrupt() {
        #expect(Cause.interruption(fiberID: 42).firstInterruptor == 42)
        #expect(Cause.failure("error").firstInterruptor == nil)
    }

    @Test("interruptors returns a set of fiber IDs")
    func interruptors() {
        let cause = Cause.combine(.interruption(fiberID: 1), .interruption(fiberID: 2))
        #expect(cause.interruptors == [1, 2])
    }

    @Test("interruptors returns empty set for non-interrupt causes")
    func interruptorsEmpty() {
        #expect(Cause.failure("error").interruptors.isEmpty)
        #expect(Cause.empty.interruptors.isEmpty)
    }

    @Test("interruptors excludes undefined fiber IDs from set")
    func interruptorsWithoutNil() {
        #expect(Cause.interruption(fiberID: nil).interruptors.isEmpty)
    }

    @Test("failures and defects list every value in order")
    func failuresAndDefects() {
        let cause = Cause(reasons: [
            .failure(Box("a")), .defect(Box("x")), .interruption(fiberID: 1), .failure(Box("b")),
        ])
        #expect(cause.failures.compactMap { $0 as? String } == ["a", "b"])
        #expect(cause.defects.compactMap { $0 as? String } == ["x"])
    }

    @Test("map transforms error values in Fail reasons (data-first)")
    func mapFailures() {
        let mapped = Cause.failure("error").mapError { ($0 as! String).uppercased() }
        #expect(mapped.firstError as? String == "ERROR")
    }

    @Test("map does not affect Die reasons")
    func mapKeepsDefects() {
        let mapped = Cause.defect("defect").mapError { _ in "should not appear" }
        #expect(mapped.reasons.count == 1)
        #expect(mapped.hasDefects)
    }

    @Test("map does not affect Interrupt reasons")
    func mapKeepsInterrupts() {
        let mapped = Cause.interruption(fiberID: 1).mapError { _ in "should not appear" }
        #expect(mapped.reasons.count == 1)
        #expect(mapped.hasInterruptsOnly)
    }

    @Test("map maps empty cause to empty cause")
    func mapEmpty() {
        #expect(Cause.empty.mapError { _ in "x" }.isEmpty)
    }

    @Test("combine preserves unequal reasons with colliding hashes while removing duplicates")
    func combineDeduplicates() {
        let first = Cause.Reason.failure(Box(Collision("first")))
        let second = Cause.Reason.failure(Box(Collision("second")))
        let duplicate = Cause.Reason.failure(Box(Collision("first")))
        let combined = Cause.combine(
            Cause(reasons: [first, second, first]),
            Cause(reasons: [duplicate, second])
        )
        #expect(combined.failures.compactMap { ($0 as? Collision)?.value } == ["first", "second"])
        #expect(Cause.combine(combined, Cause(reasons: [duplicate])).reasons.count == 2)
    }

    @Test("combine merges two causes (data-first)")
    func combineMerges() {
        #expect(Cause.combine(.failure("a"), .failure("b")).reasons.count == 2)
    }

    @Test("combine combining with empty returns the other cause")
    func combineWithEmpty() {
        let cause = Cause.failure("error")
        #expect(Cause.combine(cause, .empty).reasons.count == 1)
        #expect(Cause.combine(.empty, cause).reasons.count == 1)
    }

    @Test("combine combines mixed reason types")
    func combineMixed() {
        let combined = Cause.combine(
            .failure("error"),
            .combine(.defect("defect"), .interruption(fiberID: 1))
        )
        #expect(combined.reasons.count == 3)
    }

    @Test("combine keeps interruptions by different fibers and merges equal ones")
    func combineInterruptions() {
        let combined = Cause.combine(
            Cause(reasons: [.interruption(fiberID: 1), .interruption(fiberID: nil)]),
            Cause(reasons: [.interruption(fiberID: 1), .interruption(fiberID: 2)])
        )
        #expect(combined.reasons.count == 3)
    }

    @Test("annotate attaches annotations to a cause (data-first)")
    func annotate() {
        let annotated = Cause.failure("error").annotated(with: "span", "load")
        #expect(annotated.reasons.count == 1)
        #expect(annotated.annotations["span"] as? String == "load")
    }

    @Test("annotate does not mutate the original cause")
    func annotateCopies() {
        let original = Cause.failure("error")
        _ = original.annotated(with: "span", "load")
        #expect(original.annotations.isEmpty)
    }

    @Test("description renders reasons in Effect's notation")
    func description() {
        let cause = Cause(reasons: [
            .failure(Box("error")), .defect(Box(1)), .interruption(fiberID: 3),
            .interruption(fiberID: nil),
        ])
        #expect(
            cause.description == #"Cause([Fail("error"), Die(1), Interrupt(3), Interrupt(nil)])"#
        )
    }

    @Test("pretty renders every reason and the annotations")
    func formattedDescription() {
        let cause = Cause(reasons: [.failure(Box(TestError("boom"))), .interruption(fiberID: 7)])
            .annotated(with: "span", "load")
        let report = cause.formattedDescription()
        #expect(report.hasPrefix("Cause with 2 reasons:"))
        #expect(report.contains("1. Failure: "))
        #expect(report.contains("boom"))
        #expect(report.contains("2. Interrupted by fiber #7"))
        #expect(report.contains("Annotations:\n  span: load"))
    }

    @Test("pretty returns a string for empty cause")
    func formattedEmpty() {
        #expect(Cause.empty.formattedDescription() == "Empty cause")
    }
}

/// A value whose hash always collides, so equality alone tells instances apart.
private struct Collision: Hashable {
    let value: String

    init(_ value: String) {
        self.value = value
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(0)
    }
}
