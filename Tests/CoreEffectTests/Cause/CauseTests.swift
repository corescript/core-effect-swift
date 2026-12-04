import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Cause.test.ts`.
@Suite("Cause")
struct CauseTests {
    @Suite("empty")
    struct Empty {
        @Test("has no reasons")
        func hasNoReasons() {
            #expect(Cause.empty.reasons.isEmpty)
            #expect(Cause.empty.isEmpty)
        }
    }

    @Suite("fail")
    struct Fail {
        @Test("creates a cause with a single Fail reason")
        func singleReason() {
            let cause = Cause.failure("error")
            #expect(cause.reasons.count == 1)
            #expect(cause.hasFailures)
        }

        @Test("preserves the error value")
        func preservesValue() {
            #expect(Cause.failure("error").firstError as? String == "error")
        }

        @Test("works with various error types")
        func variousTypes() {
            let object = Token()
            #expect(Cause.failure(object).firstError as? Token === object)
            #expect(Cause.failure(TestError("boom")).firstError as? TestError == TestError("boom"))
        }
    }

    @Suite("die")
    struct Die {
        @Test("creates a cause with a single Die reason")
        func singleReason() {
            let cause = Cause.defect("defect")
            #expect(cause.reasons.count == 1)
            #expect(cause.hasDefects)
        }

        @Test("preserves the defect value")
        func preservesValue() {
            #expect(Cause.defect("defect").firstDefect as? String == "defect")
        }

        @Test("works with Error instances")
        func errorInstances() {
            #expect(Cause.defect(TestError("boom")).firstDefect as? TestError == TestError("boom"))
        }
    }

    @Suite("interrupt")
    struct Interrupt {
        @Test("creates a cause with a single Interrupt reason")
        func singleReason() {
            let cause = Cause.interruption(fiberID: 123)
            #expect(cause.reasons.count == 1)
            #expect(cause.hasInterrupts)
        }

        @Test("preserves the fiber ID")
        func preservesFiberID() {
            #expect(Cause.interruption(fiberID: 42).firstInterruptor == 42)
        }

        @Test("allows undefined fiber ID")
        func allowsNilFiberID() {
            let cause = Cause.interruption(fiberID: nil)
            guard case .interruption(let fiberID) = cause.reasons.first else {
                Issue.record("expected an interruption")
                return
            }
            #expect(fiberID == nil)
        }
    }

    @Suite("fromReasons")
    struct FromReasons {
        @Test("creates a cause from an array of reasons")
        func fromArray() {
            let cause = Cause(reasons: [.failure(Box("err1")), .failure(Box("err2"))])
            #expect(cause.reasons.count == 2)
        }

        @Test("creates empty cause from empty array")
        func fromEmptyArray() {
            #expect(Cause(reasons: []).reasons.isEmpty)
        }

        @Test("supports mixed reason types")
        func mixed() {
            let cause = Cause(reasons: [
                .failure(Box("error")), .defect(Box("defect")), .interruption(fiberID: 1),
            ])
            #expect(cause.reasons.count == 3)
        }
    }

    @Suite("hasFails")
    struct HasFails {
        @Test("returns true when cause has Fail reasons")
        func present() {
            #expect(Cause.failure("error").hasFailures)
        }

        @Test("returns false when cause has no Fail reasons")
        func absent() {
            #expect(!Cause.defect("defect").hasFailures)
            #expect(!Cause.interruption(fiberID: 1).hasFailures)
            #expect(!Cause.empty.hasFailures)
        }

        @Test("returns true for combined cause with at least one Fail")
        func combined() {
            #expect(Cause.combine(.defect("defect"), .failure("error")).hasFailures)
        }
    }

    @Suite("hasDies")
    struct HasDies {
        @Test("returns true when cause has Die reasons")
        func present() {
            #expect(Cause.defect("defect").hasDefects)
        }

        @Test("returns false when cause has no Die reasons")
        func absent() {
            #expect(!Cause.failure("error").hasDefects)
            #expect(!Cause.interruption(fiberID: 1).hasDefects)
            #expect(!Cause.empty.hasDefects)
        }
    }

    @Suite("hasInterrupts")
    struct HasInterrupts {
        @Test("returns true when cause has Interrupt reasons")
        func present() {
            #expect(Cause.interruption(fiberID: 1).hasInterrupts)
        }

        @Test("returns false when cause has no Interrupt reasons")
        func absent() {
            #expect(!Cause.failure("error").hasInterrupts)
            #expect(!Cause.defect("defect").hasInterrupts)
            #expect(!Cause.empty.hasInterrupts)
        }
    }

    @Suite("hasInterruptsOnly")
    struct HasInterruptsOnly {
        @Test("returns true when all reasons are Interrupts")
        func onlyInterrupts() {
            #expect(Cause.interruption(fiberID: 1).hasInterruptsOnly)
            let combined = Cause.combine(.interruption(fiberID: 1), .interruption(fiberID: 2))
            #expect(combined.hasInterruptsOnly)
        }

        @Test("returns false for empty cause")
        func empty() {
            #expect(!Cause.empty.hasInterruptsOnly)
        }

        @Test("returns false when mixed with other reason types")
        func mixed() {
            #expect(!Cause.combine(.interruption(fiberID: 1), .failure("error")).hasInterruptsOnly)
        }
    }
}
