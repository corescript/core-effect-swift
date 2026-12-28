import Effect
import Synchronization
import Testing

/// A failure a consumer's flaky operation fails with.
private struct FlakyError: Error, Equatable {
    let attempt: Int
}

/// A logger a consumer writes to keep entries.
private final class KeepingLogger: Logger {
    private let kept = Mutex<[LogEntry]>([])

    var entries: [LogEntry] { kept.withLock { $0 } }

    func log(_ entry: LogEntry) {
        kept.withLock { $0.append(entry) }
    }
}

// Time, schedules, randomness, logging and tracing, used as a dependent package uses them:
// through `import Effect` alone.
@Suite("Effect time and observability as a dependency")
struct TimeAndObservabilityTests {
    @Test("A sleep finishes within its timeout, and a late effect fails with TimeoutError")
    func clockAndTimeouts() async throws {
        let onTime: Effect<Int, TimeoutError, NoRequirements> =
            Effect.sleep(for: .milliseconds(1)).as(1).timeout(after: .seconds(30))
        #expect(try await Effect.run(onTime) == 1)
        await #expect(throws: TimeoutError(duration: .milliseconds(1))) {
            try await Effect.run(
                Effect<Int, Never, NoRequirements>.never.timeout(after: .milliseconds(1))
            )
        }
    }

    @Test("A schedule retries a typed failure, seeing each one as its input")
    func scheduleRetries() async throws {
        let attempts = Mutex(0)
        let flaky = Effect<Int, FlakyError, NoRequirements>.suspend {
            let attempt = attempts.withLock { attempts in
                attempts += 1
                return attempts
            }
            return attempt < 3 ? .fail(FlakyError(attempt: attempt)) : .succeed(attempt)
        }
        let retried = flaky.retry(Schedule.recurs(5).while { $0.input.attempt < 3 })
        #expect(try await Effect.run(retried) == 3)
    }

    @Test("A seed makes random draws repeatable")
    func seededRandom() async throws {
        let draws = Effect.all(Effect.randomInt(in: 1...6), .randomDouble).withRandomSeed(42)
        let first = try await Effect.run(draws)
        let second = try await Effect.run(draws)
        #expect(first == second)
    }

    @Test("A logger and a span see what the effect logged and where it failed")
    func loggingAndTracing() async throws {
        let logger = KeepingLogger()
        let program = Effect.logWarning(
            "low stock",
            Cause<FlakyError>.failure(FlakyError(attempt: 1))
        )
        .annotateLogs("sku", "A-1")
        .andThen(Effect<Void, FlakyError, NoRequirements>.fail(FlakyError(attempt: 2)))
        .withSpan("restock")
        .providingReference(References.Logger.self, logger)
        let exit = await Effect.runExit(program)
        let entry = try #require(logger.entries.first)
        #expect(entry.level == .warning)
        #expect(entry.annotations["sku"] as? String == "A-1")
        #expect(entry.cause.firstError as? FlakyError == FlakyError(attempt: 1))
        #expect(exit.cause?.formattedDescription().contains("at restock") == true)
    }
}
