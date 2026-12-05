import Effect
import Testing

/// A scoped effect that needs the audit service: it records its value and adds a finalizer.
private func auditedResource(_ value: Int, _ log: Log) -> ScopedEffect<
    Int, TestError, any ProvidesAudit
> {
    audited(value).flatMap { value in
        Effect.addFinalizer(log.record("close \(value)")).as(value).widenFailure()
    }
}

/// Runs the scoped `effect` in a scope, with the audit service writing to `log`.
private func runScoped<Success: Sendable, Failure: Error>(
    _ effect: ScopedEffect<Success, Failure, any ProvidesAudit>,
    _ log: Log
) async -> Exit<Success, Failure> {
    await runAudited(Effect.scoped(effect), log)
}

/// The requirement lattice for the scoped combinators: a scoped effect that needs services takes,
/// wherever it takes an effect, scoped or not, one that needs no services.
@Suite("Requirement subsumption on ScopedEffect")
struct ScopedRequirementSubsumptionTests {
    @Test("flatMap, andThen and tap take effects, scoped or not, that need no services")
    func sequencing() async throws {
        let log = Log()
        let plain = Plain(log: log)
        let effect = auditedResource(1, log)
            .flatMap { plain.value($0 + 1) }
            .flatMap { plain.resource($0 + 1) }
            .tap { plain.note("tap \($0)") }
            .tap { _ in plain.resource(9) }
            .andThen(plain.value(4))
        #expect(try await runScoped(effect, log).value() == 4)
        #expect(
            log.entries == [
                "audit 1", "value 2", "value 3", "tap 3", "value 9", "value 4", "release 9",
                "release 3", "close 1",
            ]
        )
    }

    @Test("zip, zipLeft, zipRight, zipWith, when and unless take effects that need no services")
    func zipsAndConditions() async throws {
        let log = Log()
        let plain = Plain(log: log)
        #expect(
            try await runScoped(auditedResource(1, log).zip(plain.value(2)), log).value() == (1, 2)
        )
        let left = auditedResource(1, log).zipLeft(plain.resource(2), concurrent: true)
        #expect(try await runScoped(left, log).value() == 1)
        #expect(
            try await runScoped(auditedResource(1, log).zipRight(plain.value(2)), log).value() == 2
        )
        let sum = auditedResource(1, log).zipWith(plain.value(2)) { $0 + $1 }
        #expect(try await runScoped(sum, log).value() == 3)
        #expect(
            try await runScoped(auditedResource(1, log).when(plain.flag(false)), log).value() == nil
        )
        #expect(
            try await runScoped(auditedResource(1, log).unless(plain.flag(false)), log).value() == 1
        )
    }

    @Test("a scoped effect that cannot fail chains into effects that need no services and can")
    func neverIntoFailing() async throws {
        let log = Log()
        let plain = Plain(log: log)
        let neverFails = auditedResource(1, log).orElseSucceed(0)
        let flatMapped: ScopedEffect<Int, TestError, any ProvidesAudit> = neverFails.flatMap {
            plain.resource($0 + 1)
        }
        let sequenced: ScopedEffect<Int, TestError, any ProvidesAudit> =
            neverFails
            .andThen(plain.value(5))
        #expect(try await runScoped(flatMapped, log).value() == 2)
        #expect(try await runScoped(sequenced, log).value() == 5)
    }

    @Test("error management takes handlers, scoped or not, that need no services")
    func recovery() async throws {
        let log = Log()
        let plain = Plain(log: log)
        let failing = auditedResource(1, log).andThen(plain.value(0)).flatMap { _ in
            ScopedEffect<Int, TestError, NoRequirements>.fail(TestError("e"))
        }
        let dying = auditedResource(1, log).flatMap { _ in
            ScopedEffect<Int, TestError, NoRequirements>.die(TestError("d"))
        }
        #expect(try await runScoped(failing.catch { _ in plain.resource(10) }, log).value() == 10)
        #expect(try await runScoped(failing.catch { _ in plain.value(11) }, log).value() == 11)
        let caughtIf = failing.catchIf({ _ in true }, handler: { _ in plain.resource(12) })
        #expect(try await runScoped(caughtIf, log).value() == 12)
        #expect(
            try await runScoped(dying.catchCause { _ in plain.resource(13) }, log).value() == 13
        )
        #expect(
            try await runScoped(dying.catchDefect { _ in plain.resource(14) }, log).value() == 14
        )
        #expect(try await runScoped(failing.orElse { plain.resource(15) }, log).value() == 15)
        let tapped = failing.tapError { plain.note("error \($0.message)") }
            .tapCause { _ in plain.note("cause") }
        #expect(await runScoped(tapped, log).cause?.firstError == TestError("e"))
        #expect(await runScoped(dying.tapDefect { _ in plain.note("defect") }, log).hasDefects)
        #expect(log.entries.contains("error e") && log.entries.contains("defect"))
    }

    @Test("finalization takes finalizers that need no services")
    func finalization() async {
        let log = Log()
        let plain = Plain(log: log)
        let failing = auditedResource(1, log).flatMap { _ in
            ScopedEffect<Int, TestError, NoRequirements>.fail(TestError("e"))
        }
        let finalized =
            failing
            .onError { _ in plain.finalizer("onError") }
            .onInterrupt { _ in plain.finalizer("not interrupted") }
            .onExit { _ in plain.finalizer("onExit") }
            .ensuring(plain.finalizer("ensuring"))
        #expect(await runScoped(finalized, log).cause?.firstError == TestError("e"))
        #expect(log.entries == ["audit 1", "onError", "onExit", "ensuring", "close 1"])
    }
}
