import CoreEffect
import CoreEffectTesting
import Synchronization
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Logger.test.ts`.
@Suite("Logger")
struct LoggerTests {
    /// Runs `effect` with a logger capturing its entries and returns them.
    private static func entries(_ effect: Effect) async throws -> [LogEntry] {
        let logger = TestLogger()
        _ = try await run(effect.locally(References.logger, logger as any Logger))
        return logger.entries
    }

    /// Runs on the virtual clock, as upstream's `it.effect` does, so the span lasts exactly 0 ms.
    @Test("should output logs")
    func outputsLogs() async throws {
        let logger = TestLogger()
        _ = try await runTest(
            Effect.logInfo("info", "message").annotateLogs("key", "value").withLogSpan("span")
                .locally(References.logger, logger as any Logger)
        )
        let entries = logger.entries
        #expect(entries.count == 1)
        let entry = try #require(entries.first)
        #expect(entry.level == .info)
        #expect(entry.messages.compactMap { $0 as? String } == ["info", "message"])
        #expect(entry.annotations["key"] as? String == "value")
        #expect(entry.spans.map(\.label) == ["span"])
        #expect(entry.description.contains(" level=INFO fiber=#\(entry.fiberID) "))
        #expect(entry.description.contains(" span=0ms"))
    }

    @Test("formatLogFmt does not double quote string messages or annotations")
    func logFmtQuoting() async throws {
        let entries = try await Self.entries(
            Effect.logInfo("Welcome to the Effect Playground!")
                .annotateLogs([
                    "annotation1": "first", "annotation2": "second", "annotation3": "\"omg\"",
                ])
        )
        let line = try #require(entries.first).description
        #expect(line.contains(#"message="Welcome to the Effect Playground!""#))
        #expect(line.contains("annotation1=first"))
        #expect(line.contains("annotation2=second"))
        #expect(line.contains(#"annotation3="\"omg\"""#))
    }

    @Test("formatLogFmt writes the timestamp, level, fiber, cause and spans of an entry")
    func logFmtLine() {
        let entry = LogEntry(
            level: .warning,
            messages: ["slow request"],
            cause: .failure("timeout"),
            annotations: ["user id": "42"],
            spans: [LogSpan(label: "request", start: Instant(millisecondsSinceEpoch: 1000))],
            fiberID: 7,
            timestamp: Instant(millisecondsSinceEpoch: 1_704_067_201_250)
        )
        #expect(
            entry.description
                == #"timestamp=2024-01-01T00:00:01.250Z level=WARN fiber=#7 "#
                + #"message="slow request" cause="Cause with 1 reason:\n  1. Failure: \"timeout\" "#
                + #"(Swift.String)" request=1704067200250ms user_id=42"#
        )
    }

    @Test("default logger preserves message item order when logging a cause")
    func causeTakenOutOfMessages() async throws {
        let entries = try await Self.entries(Effect.log("first", Cause.failure("boom"), "second"))
        let entry = try #require(entries.first)
        #expect(entry.messages.compactMap { $0 as? String } == ["first", "second"])
        #expect(entry.cause.firstError as? String == "boom")
        #expect(entry.description.contains("message=first message=second cause="))
    }

    @Test("runs Logger.make synchronously in the logging fiber and defects on throw")
    func loggerRunsInFiberAndDefects() async throws {
        let logger = ThrowingLogger()
        let program = Effect.fiberID
            .flatMap(as: Int.self) { id in
                Effect.log("ok")
                    .andThen(.sync { logger.events.withLock { $0.append("after-ok") } })
                    .andThen(Effect.log("boom").exit)
                    .map { exit in (id, exit as! Exit) }
            }
            .locally(References.logger, logger as any Logger)
        let (id, exit) = try await value(program, as: (Int, Exit).self)
        #expect(logger.events.withLock { $0 } == ["log:\(id):ok", "after-ok", "log:\(id):boom"])
        #expect(exit.cause?.firstDefect as? LoggerFailure == LoggerFailure())
    }

    @Test("entries below the minimum log level are dropped")
    func minimumLogLevel() async throws {
        let entries = try await Self.entries(
            Effect.logDebug("hidden").andThen(.logInfo("shown"))
                .andThen(
                    Effect.logDebug("now shown").locally(References.minimumLogLevel, LogLevel.debug)
                )
                .andThen(Effect.logFatal("off").locally(References.minimumLogLevel, LogLevel.none))
        )
        #expect(entries.map(\.message) == ["shown", "now shown"])
        #expect(try await value(.reference(References.minimumLogLevel), as: LogLevel.self) == .info)
    }

    @Test("each level function logs at its level")
    func levelFunctions() async throws {
        let entries = try await Self.entries(
            Effect.all([
                .logTrace("t"), .logDebug("d"), .logInfo("i"), .logWarning("w"), .logError("e"),
                .logFatal("f"), .log("l"),
            ])
            .locally(References.minimumLogLevel, LogLevel.all)
        )
        #expect(entries.map(\.level) == [.trace, .debug, .info, .warning, .error, .fatal, .info])
        #expect(
            LogLevel.allCases.map(\.description) == [
                "ALL", "TRACE", "DEBUG", "INFO", "WARN", "ERROR", "FATAL", "OFF",
            ]
        )
    }

    @Test("log spans report the time since they started on the fiber's clock")
    func logSpansMeasureVirtualTime() async throws {
        let program = Effect.sleep(for: .milliseconds(1500)).andThen(.log("done"))
            .withLogSpan("inner").withLogSpan("outer")
            .forkChild()
            .flatMap(as: Fiber.self) { fiber in
                TestClock.advance(by: .seconds(2)).andThen(fiber.join)
            }
            .andThen(TestLogger.capturedEntries)
        let entry = try #require(try await runTest(program) as? [LogEntry]).first
        #expect(entry?.spans.map(\.label) == ["inner", "outer"])
        #expect(entry?.timestamp == Instant(millisecondsSinceEpoch: 1500))
        #expect(entry?.description.contains("inner=1500ms outer=1500ms") == true)
    }

    @Test("the logger reference defaults to the default logger")
    func defaultLogger() async throws {
        #expect(
            try await value(.reference(References.logger), as: (any Logger).self) is DefaultLogger
        )
    }
}

private struct LoggerFailure: Error, Equatable {}

/// A logger that records each message with its fiber and throws on "boom".
private final class ThrowingLogger: Logger {
    let events = Mutex<[String]>([])

    func log(_ entry: LogEntry) throws {
        events.withLock { $0.append("log:\(entry.fiberID):\(entry.message)") }
        if entry.message == "boom" { throw LoggerFailure() }
    }
}
