import Effect
import Synchronization
import Testing

/// The typed side of Effect 4.1.7 `packages/effect/test/Logger.test.ts`: typed loggers receive
/// typed entries, a typed cause among the messages becomes the entry's cause, and the logging
/// references read and write typed values.
@Suite("Logging")
struct LoggingTests {
    @Test("should output logs")
    func outputsLogs() async throws {
        let logger = CapturingLogger()
        try await Effect.run(
            Effect.logInfo("info", 1)
                .andThen(Effect.logWarning("warn"))
                .andThen(Effect.logError("error"))
                .annotateLogs("key", "value")
                .withLogSpan("span")
                .providingReference(References.Logger.self, logger)
        )
        let entries = logger.entries
        #expect(entries.map(\.level) == [.info, .warning, .error])
        #expect(entries.map(\.message) == ["info 1", "warn", "error"])
        #expect(entries.allSatisfy { $0.annotations["key"] as? String == "value" })
        #expect(entries.allSatisfy { $0.spans.map(\.label) == ["span"] })
    }

    @Test("a typed cause among the messages becomes the entry's cause")
    func typedCauseIsTheEntryCause() async throws {
        let logger = CapturingLogger()
        try await Effect.run(
            Effect.logError("failed", Cause<TestError>.failure(TestError("boom")), "after")
                .providingReference(References.Logger.self, logger)
        )
        let entry = try #require(logger.entries.first)
        #expect(entry.messages.compactMap { $0 as? String } == ["failed", "after"])
        #expect(entry.cause.firstError as? TestError == TestError("boom"))
    }

    @Test("entries below the minimum log level are dropped")
    func minimumLevel() async throws {
        let logger = CapturingLogger()
        try await Effect.run(
            Effect.logDebug("hidden").andThen(Effect.logTrace("hidden"))
                .andThen(
                    Effect.logDebug("shown")
                        .providingReference(References.MinimumLogLevel.self, .debug)
                )
                .andThen(Effect.log(level: .none, ["never"]))
                .providingReference(References.Logger.self, logger)
        )
        #expect(logger.entries.map(\.message) == ["shown"])
        #expect(References.MinimumLogLevel.defaultValue == .info)
    }

    @Test("annotations and log spans read back through their references")
    func annotationReferences() async throws {
        let (annotations, spans, level) = try await Effect.run(
            Effect.all(
                Effect.reference(References.CurrentLogAnnotations.self),
                Effect.reference(References.CurrentLogSpans.self),
                Effect.reference(References.MinimumLogLevel.self)
            )
            .annotateLogs(["user": "u1", "attempt": 2])
            .withLogSpan("request")
            .locally(References.MinimumLogLevel.self, .warning)
        )
        #expect(annotations.keys == ["attempt", "user"])
        #expect(annotations["attempt"] as? Int == 2)
        #expect(spans.map(\.label) == ["request"])
        #expect(level == .warning)
    }

    @Test("runs Logger.make synchronously in the logging fiber and defects on throw")
    func throwingLoggerDies() async {
        let exit = await Effect.runExit(
            Effect.log("x").providingReference(References.Logger.self, ThrowingLogger())
        )
        #expect(exit.cause?.firstDefect?.value as? TestError == TestError("logger"))
    }

    @Test("the logger reference defaults to the default logger")
    func defaultLogger() async throws {
        #expect(References.Logger.defaultValue is DefaultLogger)
        #expect(
            try await Effect.run(
                Effect.reference(References.Logger.self).map { $0 is DefaultLogger }
            )
        )
    }

    @Test("LogEntry describes itself as a logfmt line")
    func logfmt() {
        let entry = LogEntry(
            level: .warning,
            messages: ["two words"],
            annotations: ["key": "value"],
            fiberID: 3,
            timestamp: .epoch
        )
        #expect(
            entry.description
                == "timestamp=1970-01-01T00:00:00.000Z level=WARN fiber=#3 message=\"two words\" "
                + "key=value"
        )
    }
}

/// A logger that keeps the entries it receives.
private final class CapturingLogger: Logger {
    private let captured = Mutex<[LogEntry]>([])

    var entries: [LogEntry] { captured.withLock { $0 } }

    func log(_ entry: LogEntry) {
        captured.withLock { $0.append(entry) }
    }
}

/// A logger that always throws.
private struct ThrowingLogger: Logger {
    func log(_ entry: LogEntry) throws {
        throw TestError("logger")
    }
}
