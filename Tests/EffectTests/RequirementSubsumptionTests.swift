import Effect
import Testing

@Service("tests/Audit")
protocol Audit: Sendable {
    func record(_ entry: String) -> Effect<Void, Never, NoRequirements>
}

struct LogAudit: Audit {
    let log: Log

    func record(_ entry: String) -> Effect<Void, Never, NoRequirements> {
        log.record("audit \(entry)")
    }
}

/// Effects of named types that need no services, as a dependent's helpers return them.
struct Plain: Sendable {
    let log: Log

    func value(_ value: Int) -> Effect<Int, TestError, NoRequirements> {
        log.record("value \(value)").as(value).widenFailure()
    }

    func note(_ entry: String) -> Effect<Void, TestError, NoRequirements> {
        log.record(entry).widenFailure()
    }

    func finalizer(_ entry: String) -> Effect<Void, Never, NoRequirements> {
        log.record(entry)
    }

    func flag(_ value: Bool) -> Effect<Bool, TestError, NoRequirements> {
        .succeed(value)
    }

    func resource(_ resource: Int) -> ScopedEffect<Int, TestError, NoRequirements> {
        Effect.acquireRelease(acquire: value(resource)) { _, _ in
            log.record("release \(resource)")
        }
    }
}

/// An effect that needs the audit service.
func audited(_ value: Int) -> Effect<Int, TestError, any ProvidesAudit> {
    #effect {
        #yield(#yield((any Audit).self).record("\(value)"))
        return value
    }
}

/// Runs `effect` with the audit service writing to `log`.
func runAudited<Success: Sendable, Failure: Error>(
    _ effect: Effect<Success, Failure, any ProvidesAudit>,
    _ log: Log
) async -> Exit<Success, Failure> {
    await Effect.runExit(effect.providingService(AuditService.self, LogAudit(log: log)))
}

/// CS-0001's requirement lattice (`any A & B <: any A <: Any`) for the shared combinators: an
/// effect that needs services takes, wherever it takes an effect, one that needs no services.
@Suite("Requirement subsumption on Effect")
struct RequirementSubsumptionTests {
    @Test("flatMap, andThen and tap take effects that need no services")
    func sequencing() async throws {
        let log = Log()
        let plain = Plain(log: log)
        let effect = audited(1)
            .flatMap { plain.value($0 + 1) }
            .tap { plain.note("tap \($0)") }
            .andThen(plain.value(3))
        #expect(try await runAudited(effect, log).value() == 3)
        #expect(log.entries == ["audit 1", "value 2", "tap 2", "value 3"])
    }

    @Test("zip, zipLeft, zipRight and zipWith take effects that need no services")
    func zips() async throws {
        let log = Log()
        let plain = Plain(log: log)
        let pair = audited(1).zip(plain.value(2))
        #expect(try await runAudited(pair, log).value() == (1, 2))
        #expect(try await runAudited(audited(1).zipLeft(plain.value(2)), log).value() == 1)
        let right = audited(1).zipRight(plain.value(2), concurrent: true)
        #expect(try await runAudited(right, log).value() == 2)
        let sum = audited(1).zipWith(plain.value(2), concurrent: true) { $0 + $1 }
        #expect(try await runAudited(sum, log).value() == 3)
    }

    @Test("when and unless take conditions that need no services")
    func conditions() async throws {
        let plain = Plain(log: Log())
        let log = Log()
        #expect(try await runAudited(audited(1).when(plain.flag(true)), log).value() == 1)
        #expect(try await runAudited(audited(1).unless(plain.flag(true)), log).value() == nil)
        #expect(log.entries == ["audit 1"])
    }

    @Test("an effect that cannot fail chains into one that needs no services and can")
    func neverIntoFailing() async throws {
        let log = Log()
        let plain = Plain(log: log)
        let neverFails: Effect<Int, Never, any ProvidesAudit> = audited(1).orElseSucceed(0)
        let flatMapped: Effect<Int, TestError, any ProvidesAudit> = neverFails.flatMap {
            plain.value($0 + 1)
        }
        let sequenced: Effect<Int, TestError, any ProvidesAudit> = neverFails.andThen(
            plain.value(5)
        )
        #expect(try await runAudited(flatMapped, log).value() == 2)
        #expect(try await runAudited(sequenced, log).value() == 5)
    }

    @Test("an effect chains into a scoped effect that needs no services, staying scoped")
    func intoScoped() async throws {
        let log = Log()
        let plain = Plain(log: log)
        let flatMapped: ScopedEffect<Int, TestError, any ProvidesAudit> = audited(1).flatMap {
            plain.resource($0 + 1)
        }
        let sequenced: ScopedEffect<Int, TestError, any ProvidesAudit> = audited(1)
            .andThen(plain.resource(3))
        #expect(try await runAudited(Effect.scoped(flatMapped), log).value() == 2)
        #expect(try await runAudited(Effect.scoped(sequenced), log).value() == 3)
        #expect(
            log.entries == [
                "audit 1", "value 2", "release 2", "audit 1", "value 3", "release 3",
            ]
        )
    }

    @Test("catch, catchIf, catchCause, catchDefect and orElse take handlers that need no services")
    func recovery() async throws {
        let log = Log()
        let plain = Plain(log: log)
        let failing = audited(1).andThen(
            Effect<Int, TestError, NoRequirements>.fail(TestError("e"))
        )
        let dying = audited(1).andThen(Effect<Int, TestError, NoRequirements>.die(TestError("d")))
        #expect(try await runAudited(failing.catch { _ in plain.value(10) }, log).value() == 10)
        let caughtIf = failing.catchIf({ $0.message == "e" }, handler: { _ in plain.value(11) })
        #expect(try await runAudited(caughtIf, log).value() == 11)
        #expect(try await runAudited(dying.catchCause { _ in plain.value(12) }, log).value() == 12)
        #expect(try await runAudited(dying.catchDefect { _ in plain.value(13) }, log).value() == 13)
        #expect(try await runAudited(failing.orElse { plain.value(14) }, log).value() == 14)
    }

    @Test("tapError, tapCause and tapDefect take effects that need no services")
    func taps() async {
        let log = Log()
        let plain = Plain(log: log)
        let failing = audited(1).andThen(
            Effect<Int, TestError, NoRequirements>.fail(TestError("e"))
        )
        let dying = audited(2).andThen(Effect<Int, TestError, NoRequirements>.die(TestError("d")))
        let tapped = failing.tapError { plain.note("error \($0.message)") }
            .tapCause { plain.note("cause \($0.failures.count)") }
        #expect(await runAudited(tapped, log).cause?.firstError == TestError("e"))
        #expect(await runAudited(dying.tapDefect { _ in plain.note("defect") }, log).hasDefects)
        #expect(log.entries == ["audit 1", "error e", "cause 1", "audit 2", "defect"])
    }

    @Test("ensuring, onExit, onInterrupt and onError take finalizers that need no services")
    func finalization() async {
        let log = Log()
        let plain = Plain(log: log)
        let failing = audited(1).andThen(
            Effect<Int, TestError, NoRequirements>.fail(TestError("e"))
        )
        let finalized =
            failing
            .onError { _ in plain.finalizer("onError") }
            .onInterrupt { _ in plain.finalizer("not interrupted") }
            .onExit { exit in plain.finalizer("onExit \(exit.isFailure)") }
            .ensuring(plain.finalizer("ensuring"))
        #expect(await runAudited(finalized, log).cause?.firstError == TestError("e"))
        #expect(log.entries == ["audit 1", "onError", "onExit true", "ensuring"])
    }

    @Test("constructors in a continuation still take the receiver's exact requirements")
    func constructorsInContinuations() async throws {
        let log = Log()
        let effect = audited(1)
            .flatMap { value in Effect.succeed(value + 1) }
            .catch { _ in .succeed(0) }
            .ensuring(.sync { log.append("done") })
        #expect(try await runAudited(effect, log).value() == 2)
        #expect(log.entries == ["audit 1", "done"])
    }
}
